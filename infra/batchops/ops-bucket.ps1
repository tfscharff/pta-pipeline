# Shared helpers for the ops bucket, dot-sourced by the scripts in this folder:
#   . (Join-Path $PSScriptRoot 'ops-bucket.ps1')
# The ops bucket holds Batch Operations manifests and reports. Its name is "ops_bucket" from
# config.json when set, otherwise pta-ops-<account id>: bucket names are global, so a plain
# "pta-ops" could belong to only one AWS account. scripts/common.py resolves the same name.

function Get-AwsAccount {
    $a = aws sts get-caller-identity --query Account --output text
    $a = "$a".Trim()
    if ($LASTEXITCODE -ne 0 -or $a -notmatch '^\d{12}$') {
        throw 'Could not read the AWS account ID with "aws sts get-caller-identity". Check the AWS CLI credentials.'
    }
    $a
}

function Get-OpsBucket {
    param([Parameter(Mandatory)] $Config, [string]$Account)
    $name = "$($Config.ops_bucket)".Trim()
    if ($name) { return $name }
    if (-not $Account) { $Account = Get-AwsAccount }
    "pta-ops-$Account"
}

# Create the ops bucket in this account if it does not exist: private, Block Public Access on,
# ACLs disabled, in the content bucket's region (Batch Operations reports must stay in the job's
# region). Safe to run again: an existing bucket of this account is left as it is.
function Initialize-OpsBucket {
    param([Parameter(Mandatory)] $Config, [string]$Account, [switch]$DryRun)
    if (-not $Account) { $Account = Get-AwsAccount }
    $name = Get-OpsBucket -Config $Config -Account $Account

    $head = aws s3api head-bucket --bucket $name --expected-bucket-owner $Account 2>&1
    if ($LASTEXITCODE -eq 0) {
        $bpa = aws s3api get-public-access-block --bucket $name --query PublicAccessBlockConfiguration --output json 2>&1
        $on = $false
        if ($LASTEXITCODE -eq 0) {
            $c = "$bpa" | ConvertFrom-Json
            $on = $c.BlockPublicAcls -and $c.IgnorePublicAcls -and $c.BlockPublicPolicy -and $c.RestrictPublicBuckets
        }
        if (-not $on) { Write-Warning "Ops bucket $name exists, but Block Public Access is not fully on. Turn on all four settings." }
        Write-Host "Ops bucket $name already exists in account $Account."
        return $name
    }
    if ("$head" -notmatch '\(404\)|Not Found') {
        throw "Cannot use ops bucket ${name}: it belongs to another AWS account, or this account may not read it ($("$head".Trim())). Set ops_bucket in config.json to a name of your own."
    }

    if (-not $Config.bucket) { throw '"bucket" is not set in config.json; the ops bucket is created in its region.' }
    $region = "$(aws s3api get-bucket-location --bucket $Config.bucket --query LocationConstraint --output text)".Trim()
    if ($LASTEXITCODE -ne 0) { throw "Could not read the region of bucket $($Config.bucket)." }
    if (-not $region -or $region -eq 'None') { $region = 'us-east-1' } elseif ($region -eq 'EU') { $region = 'eu-west-1' }

    if ($DryRun) {
        Write-Host "Dry run: would create ops bucket $name in $region (private, Block Public Access on)."
        return $name
    }
    $create = @('s3api', 'create-bucket', '--bucket', $name, '--region', $region, '--object-ownership', 'BucketOwnerEnforced')
    if ($region -ne 'us-east-1') { $create += @('--create-bucket-configuration', "LocationConstraint=$region") }
    $out = aws @create 2>&1
    if ($LASTEXITCODE -ne 0) {
        if ("$out" -match 'BucketAlreadyExists') {
            throw "The bucket name $name is already taken by another AWS account. Set ops_bucket in config.json to a name of your own."
        }
        throw "Could not create ops bucket ${name}: $("$out".Trim())"
    }
    $out = aws s3api put-public-access-block --bucket $name --region $region `
        --public-access-block-configuration 'BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true' 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Created ops bucket $name, but could not turn on Block Public Access: $("$out".Trim())" }
    Write-Host "Created ops bucket $name in $region (private, Block Public Access on)."
    $name
}
