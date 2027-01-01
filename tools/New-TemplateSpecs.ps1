<#
.SYNOPSIS

Template Spec publisher that prefers self-contained templates.

.DESCRIPTION

Uses the active Azure context and the ARM REST API to publish the complete package.

Repeated nested templates and compiler annotations increase package size. To help
stay within the Template Spec content limit, the publisher filters annotations and
deduplicates eligible templates only when needed in an in-memory publication copy.
Bicep sources and tracked ARM files are not changed.

Annotation filtering removes Bicep compiler provenance (_generator and
__bicep_imported_from!) and nested-template parameter/output/type descriptions.
It does not strip metadata indiscriminately: top-level interface descriptions,
other interface metadata, validation constraints, resource/policy metadata,
function logic and descriptions, and the complete Portal form are preserved.
Filtering targets recognized template/schema locations, not similarly named
properties in literal application data. Full module documentation remains in
the repository sources.

After filtering, packages within the size budget are published with nested
templates inline. Oversized packages use deduplication instead. If Azure rejects
an inline version with TemplateSpecTooLarge or HTTP 413, publication retries once
with a smaller, preflighted deduplicated package at the same version. Other errors
are not retried. Linked packages can prevent deployment-history Portal Redeploy;
deploy again from the original Template Spec version in that case.

For deduplication, identical eligible nested templates are identified by SHA-256
and stored once as linked artifacts inside the same Template Spec version.
References use bundled relative paths, not public URLs or separately published
Template Specs. Only templates with explicit inner expression scope are extracted;
outer/default-scope subtrees stay inline to preserve expression behavior.
Unique inner-scope ancestors of extracted duplicates are also linked when needed
to preserve relative-link origin. Pre-existing relative template links are rejected.

Before any Azure writes, every selected package and eligible retry is serialized and size-checked,
including the main template, all linked artifacts, Portal form, and location
envelope. A 16,384-byte safety reserve is included in the 2,000,000-byte budget.
Exceeding that budget stops publication. Each result reports the name/version,
packaging, checked size, and headroom together. Use -Verbose for candidate sizes.
Offline checks do not prove Azure service acceptance or deployment compatibility.

See docs\plan\architecture.md, sections Generated-template size budgets and Deduplicated
Template Spec publisher, for the design rationale and validation requirements.

The publishing resource group is named using the convention with purpose operations
unless ResourceGroupName overrides it. An existing group is reused; a missing group
is created automatically.

Use -WhatIf first and -TemplateSpecNameSuffix dedup-test for isolated test names.
Live publication and deployment validation are required before production use.

.PARAMETER Location

Required Azure region for the Template Specs and for a resource group if created.
Use the region name for the active Azure cloud, for example eastus or usgovvirginia.

.PARAMETER ResourceGroupName

Optional override for the publishing resource group. Normally omit this parameter:
the naming convention generates the name with purpose operations, for example
rg-avd-operations-use in eastus. Use the override to target a separately named group.
Whether generated or explicit, the group is reused if it exists and created if missing.

.PARAMETER NamingConvention

Optional hashtable or object using the deployment namingConvention schema, not a
file path or JSON string. The parameter declares these defaults:

  components = @('resourceType', 'workload', 'purpose', 'location')
  delimiter = '-'
  workload = 'avd'

The components array must include purpose so each Template Spec has a distinct name.
Other supported component values are environment, customToken1, customToken2, and none.
The freeform1/freeform2 names remain aliases; conflicting alias values are rejected.
Optional properties include environment, customToken1, customToken2, locationAbbreviation,
and resourceTypeCodes (for example @{ resourceGroups = 'rg'; templateSpecs = 'ts' }).
Missing properties use defaults; empty component values are omitted from names.
This controls publishing names only, not the naming of resources later deployed
through the published forms. See docs\reference\naming-convention.md for the full schema.

.PARAMETER incrementVersion
Defaults to true. Existing Template Specs get the next numeric major version.
Setting this to false overwrites the highest existing numeric version. New specs
start at 1.0.0. Version selection is numeric, not based on modification time.
Available only in the default Publish parameter set; do not combine with ResetVersions.

.PARAMETER ResetVersions

Deletes each selected existing Template Spec, including all its versions, then
recreates it at version 1.0.0. Selects the Reset parameter set and cannot be combined
with incrementVersion. Captured tags are reapplied; resource-scoped permissions are
not restored. Unselected specs are untouched. Destructive: old version references
can break, and deletion is not rolled back if publication fails. Export any versions
you need to retain first. Use -WhatIf to preview without deleting or publishing anything.

.PARAMETER TemplateSpecNameSuffix

Optional suffix appended to Template Spec names for isolated testing. It does not
change the publishing resource-group name.

.PARAMETER AddOns

Optional array of add-on catalog purposes to publish, such as session-host-replacer,
fslogix-storage, or alerts. Omit this parameter to publish all registered add-ons.
An explicitly empty array excludes all add-ons. Duplicate names are published once
in catalog order; names are case-insensitive. Unknown or blank names are rejected.
Do not combine this selector with -CreateAddOns $false.

.PARAMETER createImageManagement

Publish the Image Management Template Spec. Defaults to true; set to false to omit it.

.EXAMPLE

.\tools\New-TemplateSpecs.ps1 -Location eastus -WhatIf

Preview using default names, including resource group rg-avd-operations-use.
No resource group or Template Specs are written. Remove -WhatIf to publish.

.EXAMPLE

$naming = @{
    components = @('resourceType', 'workload', 'purpose', 'environment', 'location')
    delimiter = '-'
    workload = 'avd'
    environment = 'prod'
}
.\tools\New-TemplateSpecs.ps1 -Location eastus -NamingConvention $naming -WhatIf

Preview publishing into rg-avd-operations-prod-use, creating it if missing when
run without -WhatIf. No ResourceGroupName or creation flag is needed.

.EXAMPLE

.\tools\New-TemplateSpecs.ps1 -Location usgovvirginia -ResourceGroupName rg-template-catalog -WhatIf

Preview using an explicit publishing group while retaining default Template Spec
names. The group is reused or created automatically when run without -WhatIf.

.EXAMPLE

.\tools\New-TemplateSpecs.ps1 -Location usgovvirginia -createCustomImage $false -createImageManagement $false -createHostPool $false -AddOns 'session-host-replacer' -WhatIf

Preview only the Session Host Replacer Template Spec. Its deployment can create
the required Session Hosts Template Spec; separate publication is not required.
Use -AddOns 'session-host-replacer','alerts' to select multiple add-ons.

.EXAMPLE

.\tools\New-TemplateSpecs.ps1 -Location eastus -incrementVersion $false -WhatIf

Preview updating the highest existing numeric version of each selected spec.
New specs start at 1.0.0. No versions are deleted.

.EXAMPLE

.\tools\New-TemplateSpecs.ps1 -Location eastus -ResetVersions -WhatIf

Preview deleting the selected specs and all their versions, then recreating at 1.0.0.
Unselected specs are unchanged. Remove -WhatIf only after exporting versions you
need to retain and reviewing the destructive-action warnings.

.NOTES

Sign in and select the intended cloud and subscription before running the script.
Only Location is required. By default, Custom Image, Image Management, Host Pool, and all add-on
Template Specs are selected. The other create parameters select additional entries;
they publish templates, not workloads. These parameters are booleans, so use
-createCustomImage $false, -createImageManagement $false, -createHostPool $false, or -CreateAddOns $false to
exclude the corresponding default selections.
Use -AddOns to narrow add-on publication without changing the core create flags.

Use Get-Help .\tools\New-TemplateSpecs.ps1 -Full to read this help.

#>
[CmdletBinding(SupportsShouldProcess = $true, DefaultParameterSetName = 'Publish')]
param (
    [string]$ResourceGroupName = '',
    [Parameter(Mandatory=$true)]
    [string]$Location,
    [bool]$createSharedServices = $false,
    [bool]$createNetwork = $false,
    [bool]$createCustomImage = $true,
    [bool]$createImageManagement = $true,
    [bool]$createHostPool = $true,
    [bool]$createHostPoolPoc = $false,
    [bool]$createAutomatedHostPool = $false,
    [bool]$CreateAddOns = $true,
    [ValidateNotNull()]
    [string[]]$AddOns = @(),
    [ValidateNotNull()]
    [object]$NamingConvention = @{
        components = @('resourceType', 'workload', 'purpose', 'location')
        delimiter = '-'
        workload = 'avd'
    },
    [Parameter(ParameterSetName = 'Publish')]
    [bool]$incrementVersion = $true,
    [Parameter(Mandatory = $true, ParameterSetName = 'Reset')]
    [ValidateScript({
        if (-not $_) { throw 'Omit -ResetVersions instead of passing $false.' }
        $true
    })]
    [switch]$ResetVersions,
    [ValidatePattern('^[A-Za-z0-9_-]*$')]
    [string]$TemplateSpecNameSuffix = ''
)

$ErrorActionPreference = 'Stop'
$namingConventionSupplied = $PSBoundParameters.ContainsKey('NamingConvention')
$addOnsSupplied = $PSBoundParameters.ContainsKey('AddOns')
if ($addOnsSupplied -and -not $CreateAddOns) {
    throw 'Do not combine -AddOns with -CreateAddOns $false. Omit -AddOns when disabling all add-ons.'
}

function Get-ObjectPropertyValue {
    param (
        [Parameter(Mandatory = $true)]
        [object]$InputObject,
        [Parameter(Mandatory = $true)]
        [string]$PropertyName,
        [object]$DefaultValue
    )

    if ($InputObject -is [System.Collections.IDictionary]) {
        if ($InputObject.Contains($PropertyName) -and $null -ne $InputObject[$PropertyName]) {
            return $InputObject[$PropertyName]
        }

        return $DefaultValue
    }

    $property = $InputObject.PSObject.Properties[$PropertyName]
    if ($null -ne $property -and $null -ne $property.Value) {
        return $property.Value
    }

    return $DefaultValue
}

function Get-ConventionCustomToken {
    param (
        [Parameter(Mandatory = $true)]
        [object]$Convention,
        [Parameter(Mandatory = $true)]
        [ValidateSet(1, 2)]
        [int]$Index
    )

    $preferred = Get-ObjectPropertyValue -InputObject $Convention -PropertyName "customToken$Index"
    $legacy = Get-ObjectPropertyValue -InputObject $Convention -PropertyName "freeform$Index"
    foreach ($value in @($preferred, $legacy)) {
        if ($null -ne $value -and $value -isnot [string]) {
            throw "NamingConvention customToken$Index and freeform$Index must be strings."
        }
    }
    if ($null -ne $preferred -and $null -ne $legacy -and $preferred -cne $legacy) {
        throw "NamingConvention.customToken$Index and freeform$Index are aliases and must agree when both are supplied."
    }
    if ($null -ne $preferred) { return $preferred }
    if ($null -ne $legacy) { return $legacy }
    return ''
}

function New-ConventionName {
    param (
        [Parameter(Mandatory = $true)]
        [string[]]$Components,
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Delimiter,
        [Parameter(Mandatory = $true)]
        [string]$ResourceTypeCode,
        [Parameter(Mandatory = $true)]
        [string]$Purpose,
        [Parameter(Mandatory = $true)]
        [string]$LocationAbbreviation,
        [AllowEmptyString()]
        [string]$Workload = '',
        [AllowEmptyString()]
        [string]$Environment = '',
        [AllowEmptyString()]
        [string]$Freeform1 = '',
        [AllowEmptyString()]
        [string]$Freeform2 = ''
    )

    $values = @{
        resourceType = $ResourceTypeCode
        purpose = $Purpose
        location = $LocationAbbreviation
        workload = $Workload
        environment = $Environment
        freeform1 = $Freeform1
        freeform2 = $Freeform2
        customToken1 = $Freeform1
        customToken2 = $Freeform2
    }

    $nameParts = foreach ($component in $Components) {
        if ($component -ne 'none' -and -not [string]::IsNullOrWhiteSpace([string]$values[$component])) {
            [string]$values[$component]
        }
    }

    if ($nameParts.Count -eq 0) {
        throw "The naming convention produced an empty name for purpose '$Purpose'."
    }

    return [string]::Join($Delimiter, $nameParts)
}

function Remove-TemplateSpecSchemaAnnotations {
    param (
        [Parameter(Mandatory = $true)]
        [Newtonsoft.Json.Linq.JObject]$Schema,
        [bool]$RemoveDescriptions
    )

    $metadata = $Schema['metadata']
    if ($metadata -is [Newtonsoft.Json.Linq.JObject]) {
        if ($RemoveDescriptions) {
            $metadata.Remove('description') | Out-Null
        }
        $metadata.Remove('__bicep_imported_from!') | Out-Null
        if (-not $metadata.get_HasValues()) {
            $Schema.Remove('metadata') | Out-Null
        }
    }

    # Visit schema children only, never user data in defaultValue or allowedValues.
    foreach ($collectionName in @('properties', 'mapping')) {
        $collection = $Schema[$collectionName]
        if ($collection -is [Newtonsoft.Json.Linq.JObject]) {
            foreach ($property in @($collection.Properties())) {
                if ($property.Value -is [Newtonsoft.Json.Linq.JObject]) {
                    Remove-TemplateSpecSchemaAnnotations -Schema $property.Value -RemoveDescriptions $RemoveDescriptions
                }
            }
        }
    }
    foreach ($childName in @('items', 'additionalProperties', 'discriminator')) {
        $child = $Schema[$childName]
        if ($child -is [Newtonsoft.Json.Linq.JObject]) {
            Remove-TemplateSpecSchemaAnnotations -Schema $child -RemoveDescriptions $RemoveDescriptions
        }
    }
    if ($Schema['prefixItems'] -is [Newtonsoft.Json.Linq.JArray]) {
        foreach ($child in $Schema['prefixItems']) {
            if ($child -is [Newtonsoft.Json.Linq.JObject]) {
                Remove-TemplateSpecSchemaAnnotations -Schema $child -RemoveDescriptions $RemoveDescriptions
            }
        }
    }
}

function Remove-TemplateSpecInternalAnnotations {
    param (
        [Parameter(Mandatory = $true)]
        [Newtonsoft.Json.Linq.JToken]$Node,
        [bool]$IsRoot = $true
    )

    if ($Node -is [Newtonsoft.Json.Linq.JObject]) {
        $isTemplate = [string]$Node['$schema'] -match '^https?://schema\.management\.azure\.com/schemas/[^/]+/(?:subscription|managementGroup|tenant)?deploymentTemplate\.json#?$'
        if ($isTemplate) {
            $metadata = $Node['metadata']
            if ($metadata -is [Newtonsoft.Json.Linq.JObject]) {
                $metadata.Remove('_generator') | Out-Null
                if (-not $metadata.get_HasValues()) {
                    $Node.Remove('metadata') | Out-Null
                }
            }
            foreach ($interfaceName in @('parameters', 'outputs', 'definitions')) {
                $interface = $Node[$interfaceName]
                if ($interface -is [Newtonsoft.Json.Linq.JObject]) {
                    foreach ($property in @($interface.Properties())) {
                        if ($property.Value -is [Newtonsoft.Json.Linq.JObject]) {
                            Remove-TemplateSpecSchemaAnnotations -Schema $property.Value -RemoveDescriptions (-not $IsRoot)
                        }
                    }
                }
            }
            foreach ($namespace in $Node['functions']) {
                $members = $namespace['members']
                if ($members -is [Newtonsoft.Json.Linq.JObject]) {
                    foreach ($member in @($members.Properties())) {
                        if ($member.Value -is [Newtonsoft.Json.Linq.JObject]) {
                            Remove-TemplateSpecSchemaAnnotations -Schema $member.Value -RemoveDescriptions $false
                        }
                    }
                }
            }
        }
        foreach ($property in @($Node.Properties())) {
            if ($property.Name -notin @('metadata', 'defaultValue', 'allowedValues', 'parameters', 'outputs', 'definitions')) {
                Remove-TemplateSpecInternalAnnotations -Node $property.Value -IsRoot ($IsRoot -and -not $isTemplate)
            }
        }
    }
    elseif ($Node -is [Newtonsoft.Json.Linq.JArray]) {
        foreach ($child in $Node) {
            Remove-TemplateSpecInternalAnnotations -Node $child -IsRoot $IsRoot
        }
    }
}

function Get-DeduplicatedTemplateResources {
    param([Newtonsoft.Json.Linq.JObject]$Template)

    $result = [System.Collections.Generic.List[Newtonsoft.Json.Linq.JObject]]::new()
    $resources = $Template['resources']
    if ($resources -is [Newtonsoft.Json.Linq.JObject]) {
        foreach ($property in $resources.Properties()) {
            if ($property.Value -isnot [Newtonsoft.Json.Linq.JObject]) {
                throw "Invalid symbolic resource '$($property.Name)'."
            }
            $result.Add($property.Value)
        }
    }
    elseif ($resources -is [Newtonsoft.Json.Linq.JArray]) {
        foreach ($resource in $resources) {
            if ($resource -isnot [Newtonsoft.Json.Linq.JObject]) {
                throw 'Invalid resource in the template resources array.'
            }
            $result.Add($resource)
        }
    }
    elseif ($null -ne $resources) {
        throw 'Template resources must be an object or array.'
    }
    return ,$result
}

function Get-DeduplicatedTemplateHash {
    param([Newtonsoft.Json.Linq.JObject]$Template)

    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Template.ToString([Newtonsoft.Json.Formatting]::None))
        return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $sha.Dispose()
    }
}

function Find-DeduplicatedTemplateCandidates {
    param(
        [Newtonsoft.Json.Linq.JObject]$Template,
        [hashtable]$Candidates
    )

    foreach ($resource in (Get-DeduplicatedTemplateResources -Template $Template)) {
        if ([string]$resource['type'] -ine 'Microsoft.Resources/deployments') { continue }
        $properties = $resource['properties']
        if ($properties -isnot [Newtonsoft.Json.Linq.JObject]) { continue }
        $link = $properties['templateLink']
        if ($link -is [Newtonsoft.Json.Linq.JObject] -and $null -ne $link['relativePath']) {
            throw 'This publisher requires self-contained ARM input. Pre-existing relativePath template links are not supported; no package has been published.'
        }
        $child = $properties['template']
        if ($child -isnot [Newtonsoft.Json.Linq.JObject]) { continue }
        # Linked templates have inner scope. Never extract outer/default-scope templates.
        $evaluationOptions = $properties['expressionEvaluationOptions']
        if ($evaluationOptions -is [Newtonsoft.Json.Linq.JObject] -and [string]$evaluationOptions['scope'] -ieq 'inner') {
            $hash = Get-DeduplicatedTemplateHash -Template $child
            if ($Candidates.ContainsKey($hash)) {
                if (-not [Newtonsoft.Json.Linq.JToken]::DeepEquals($Candidates[$hash].Template, $child)) {
                    throw "Template hash collision for '$hash'."
                }
                $Candidates[$hash].Count++
            }
            else {
                $Candidates[$hash] = @{ Count = 1; Template = $child }
            }
        }
        Find-DeduplicatedTemplateCandidates -Template $child -Candidates $Candidates
    }
}

function ConvertTo-DeduplicatedTemplateLinks {
    param(
        [Newtonsoft.Json.Linq.JObject]$Template,
        [hashtable]$Candidates,
        [hashtable]$Artifacts,
        [bool]$InsideArtifact = $false
    )

    $hasLinkedChildren = $false
    foreach ($resource in (Get-DeduplicatedTemplateResources -Template $Template)) {
        if ([string]$resource['type'] -ine 'Microsoft.Resources/deployments') { continue }
        $properties = $resource['properties']
        if ($properties -isnot [Newtonsoft.Json.Linq.JObject]) { continue }
        $child = $properties['template']
        if ($child -isnot [Newtonsoft.Json.Linq.JObject]) { continue }
        $evaluationOptions = $properties['expressionEvaluationOptions']
        # An inline boundary loses the link origin. Outer/default scope cannot be
        # extracted safely, so leave its complete subtree inline.
        if ($evaluationOptions -isnot [Newtonsoft.Json.Linq.JObject] -or [string]$evaluationOptions['scope'] -ine 'inner') {
            continue
        }
        $hash = Get-DeduplicatedTemplateHash -Template $child
        if (-not $Artifacts.ContainsKey($hash)) {
            $artifact = $child.DeepClone()
            $childHasLinks = ConvertTo-DeduplicatedTemplateLinks -Template $artifact -Candidates $Candidates -Artifacts $Artifacts -InsideArtifact $true
            $isDuplicate = $Candidates.ContainsKey($hash) -and $Candidates[$hash].Count -gt 1
            if (-not $isDuplicate -and -not $childHasLinks) { continue }
            $Artifacts[$hash] = $artifact
        }
        $relativePath = if ($InsideArtifact) { "$hash.json" } else { "artifacts/$hash.json" }
        $properties.Remove('template') | Out-Null
        $properties.Remove('expressionEvaluationOptions') | Out-Null
        $properties['templateLink'] = [Newtonsoft.Json.Linq.JObject]::FromObject(@{ relativePath = $relativePath })
        $hasLinkedChildren = $true
    }
    return $hasLinkedChildren
}

function Get-DeduplicatedTemplateSpecPayload {
    param(
        [Parameter(Mandatory = $true)]$Package,
        [Parameter(Mandatory = $true)][string]$Location
    )

    $client = [Microsoft.Azure.Management.Resources.TemplateSpecsClient]::new(
        [Microsoft.Rest.TokenCredentials]::new('offline')
    )
    try {
        $model = [Microsoft.Azure.Management.Resources.Models.TemplateSpecVersion]::new()
        $model.Location = $Location
        $model.MainTemplate = $Package.RootTemplate
        $model.UiFormDefinition = $Package.UIFormDefinition
        $model.LinkedTemplates = $Package.Artifacts
        return [Microsoft.Rest.Serialization.SafeJsonConvert]::SerializeObject($model, $client.SerializationSettings)
    }
    finally {
        $client.Dispose()
    }
}

function New-DeduplicatedTemplateSpecPackage {
    param (
        [Parameter(Mandatory = $true)]
        [string]$TemplateFile,
        [Parameter(Mandatory = $true)]
        [string]$FormFile,
        [Parameter(Mandatory = $true)]
        [string]$Location
    )

    $package = [pscustomobject]@{
        RootTemplate = [Newtonsoft.Json.Linq.JObject]::Parse((Get-Content -LiteralPath $TemplateFile -Raw -ErrorAction Stop))
        UIFormDefinition = [Newtonsoft.Json.Linq.JObject]::Parse((Get-Content -LiteralPath $FormFile -Raw -ErrorAction Stop))
        Artifacts = [System.Collections.Generic.List[Microsoft.Azure.Management.Resources.Models.LinkedTemplateArtifact]]::new()
        InlinePayload = ''
        OriginalPayloadBytes = 0
        PayloadBytes = 0
    }
    Remove-TemplateSpecInternalAnnotations -Node $package.RootTemplate
    $package.InlinePayload = Get-DeduplicatedTemplateSpecPayload -Package $package -Location $Location
    $package.OriginalPayloadBytes = [Text.Encoding]::UTF8.GetByteCount($package.InlinePayload)
    $candidates = @{}
    Find-DeduplicatedTemplateCandidates -Template $package.RootTemplate -Candidates $candidates
    $artifacts = @{}
    $null = ConvertTo-DeduplicatedTemplateLinks -Template $package.RootTemplate -Candidates $candidates -Artifacts $artifacts
    foreach ($hash in @($artifacts.Keys | Sort-Object)) {
        $package.Artifacts.Add([Microsoft.Azure.Management.Resources.Models.LinkedTemplateArtifact]::new(
            "artifacts/$hash.json", $artifacts[$hash]
        ))
    }
    $package.PayloadBytes = [Text.Encoding]::UTF8.GetByteCount(
        (Get-DeduplicatedTemplateSpecPayload -Package $package -Location $Location)
    )
    return $package
}

function Get-TemplateSpecPublicationPlan {
    param (
        [Parameter(Mandatory = $true)]$Package,
        [Parameter(Mandatory = $true)][string]$Location
    )

    $deduplicatedPayload = Get-DeduplicatedTemplateSpecPayload -Package $Package -Location $Location
    $useInline = $Package.OriginalPayloadBytes + 16384 -le 2000000
    $retryPayload = ''
    if ($useInline -and $Package.Artifacts.Count -gt 0 -and
        $Package.PayloadBytes -lt $Package.OriginalPayloadBytes -and
        $Package.PayloadBytes + 16384 -le 2000000) {
        $retryPayload = $deduplicatedPayload
    }
    return [pscustomobject]@{
        Packaging = if ($useInline) { 'Inline' } else { 'Deduplicated' }
        Payload = if ($useInline) { $Package.InlinePayload } else { $deduplicatedPayload }
        PayloadBytes = if ($useInline) { $Package.OriginalPayloadBytes } else { $Package.PayloadBytes }
        ArtifactCount = if ($useInline) { 0 } else { $Package.Artifacts.Count }
        DeduplicatedRetryPayload = $retryPayload
    }
}

function Invoke-TemplateSpecPut {
    param (
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Payload
    )

    # -Path resolves the management endpoint from the active cloud context.
    $response = Invoke-AzRestMethod -Path $Path -Method PUT -Payload $Payload -ErrorAction Stop
    if ([int]$response.StatusCode -notin @(200, 201)) {
        throw "Template Spec PUT '$Path' failed with HTTP $($response.StatusCode): $($response.Content)"
    }
}

function Test-TemplateSpecSizeError {
    param (
        [Parameter(Mandatory = $true)][System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    $response = $ErrorRecord.Exception.PSObject.Properties['Response']
    if ($null -ne $response -and $null -ne $response.Value -and
        [int]$response.Value.StatusCode -eq 413) {
        return $true
    }
    $statusCode = $ErrorRecord.Exception.PSObject.Properties['StatusCode']
    if ($null -ne $statusCode -and $null -ne $statusCode.Value -and [int]$statusCode.Value -eq 413) {
        return $true
    }
    $details = "$($ErrorRecord.ErrorDetails)`n$($ErrorRecord.Exception.Message)"
    return $details -match '"code"\s*:\s*"TemplateSpecTooLarge"' -or
        $details -match '(?m)^\s*(?:(?:Error)?Code\s*:\s*)?TemplateSpecTooLarge\b' -or
        $details -match '\bHTTP 413\b'
}

function Publish-TemplateSpec {
    param (
        [Parameter(Mandatory = $true)][string]$ResourceId,
        [Parameter(Mandatory = $true)][string]$Version,
        [Parameter(Mandatory = $true)][string]$ParentPayload,
        [Parameter(Mandatory = $true)][string]$VersionPayload,
        [string]$DeduplicatedRetryPayload = '',
        [switch]$RecreateExisting
    )

    if ($RecreateExisting) {
        Remove-AzTemplateSpec -ResourceId $ResourceId -Force -Confirm:$false -ErrorAction Stop | Out-Null
    }
    Invoke-TemplateSpecPut -Path "$($ResourceId)?api-version=2021-05-01" -Payload $ParentPayload
    $versionPath = "$ResourceId/versions/$($Version)?api-version=2021-05-01"
    $retriedWithDeduplication = $false
    try {
        Invoke-TemplateSpecPut -Path $versionPath -Payload $VersionPayload
    }
    catch {
        if ([string]::IsNullOrEmpty($DeduplicatedRetryPayload) -or -not (Test-TemplateSpecSizeError -ErrorRecord $_)) {
            throw
        }
        Write-Warning "Inline publication of '$($ResourceId.Split('/')[-1])/$Version' exceeded Azure's size limit. Retrying once with preflighted linked-artifact deduplication. Original error: $($_.Exception.Message)"
        Write-Warning 'Linked artifacts can prevent deployment-history Portal Redeploy. Deploy again from the original Template Spec version if needed.'
        Invoke-TemplateSpecPut -Path $versionPath -Payload $DeduplicatedRetryPayload
        $retriedWithDeduplication = $true
    }
    return $retriedWithDeduplication
}

if ($ResetVersions) {
    Write-Warning 'ResetVersions will delete each selected existing Template Spec and all its versions, then recreate it at 1.0.0. Old version references can break. Resource-scoped permissions are not restored. Deletion is not rolled back if publication fails.'
}
elseif (-not $incrementVersion) {
    Write-Warning 'Version incrementing is disabled. The highest existing numeric version of each selected Template Spec will be overwritten. New specs start at 1.0.0.'
}
Write-Output "Preparing Template Spec packages for '$Location'..."
Import-Module Az.Resources -ErrorAction Stop
$Context = Get-AzContext
If ($null -eq $Context) {
    Throw 'You are not logged in to Azure. Please login to azure before continuing'
    Exit
}

# Load location abbreviations and resource type abbreviations
$locationsPath = Join-Path $PSScriptRoot -ChildPath '..\deployments\shared\data\locations.json'
$resourceAbbreviationsPath = Join-Path $PSScriptRoot -ChildPath '..\deployments\shared\data\resourceAbbreviations.json'
$locations = Get-Content -Path $locationsPath -Raw | ConvertFrom-Json
$resourceAbbreviations = Get-Content -Path $resourceAbbreviationsPath -Raw | ConvertFrom-Json

# Determine cloud environment and get location abbreviation
$cloud = $Context.Environment.Name
$isAirGappedCloud = $cloud -like 'US*'
$locationsEnvProperty = if ($isAirGappedCloud) { 'other' } else { $cloud }
$locationProperty = $locations.$locationsEnvProperty
$locationForLookup = if ($isAirGappedCloud -and $Location.Length -gt 5) {
    $Location.Substring(5)
}
else {
    $Location
}

$locationAbbr = $locationProperty.$locationForLookup.abbreviation

if ($null -eq $locationAbbr) {
    Write-Warning "Could not find abbreviation for location '$Location'. Using full location name."
    $locationAbbr = $Location
}

$components = @(Get-ObjectPropertyValue -InputObject $NamingConvention -PropertyName 'components' -DefaultValue @('resourceType', 'workload', 'purpose', 'location'))
$allowedComponents = @('resourceType', 'purpose', 'location', 'workload', 'environment', 'customToken1', 'customToken2', 'freeform1', 'freeform2', 'none')
$invalidComponents = @($components | Where-Object { $_ -notin $allowedComponents })
if ($invalidComponents.Count -gt 0) {
    throw "NamingConvention.components contains unsupported values: $($invalidComponents -join ', ')."
}
if ($components -notcontains 'purpose') {
    throw "NamingConvention.components must contain 'purpose' so each Template Spec receives a distinct name."
}

$delimiter = [string](Get-ObjectPropertyValue -InputObject $NamingConvention -PropertyName 'delimiter' -DefaultValue '-')
$workload = [string](Get-ObjectPropertyValue -InputObject $NamingConvention -PropertyName 'workload' -DefaultValue 'avd')
$environment = [string](Get-ObjectPropertyValue -InputObject $NamingConvention -PropertyName 'environment' -DefaultValue '')
$freeform1 = Get-ConventionCustomToken -Convention $NamingConvention -Index 1
$freeform2 = Get-ConventionCustomToken -Convention $NamingConvention -Index 2
$locationAbbreviationOverride = [string](Get-ObjectPropertyValue -InputObject $NamingConvention -PropertyName 'locationAbbreviation' -DefaultValue '')
if (-not [string]::IsNullOrWhiteSpace($locationAbbreviationOverride)) {
    $locationAbbr = $locationAbbreviationOverride
}

$resourceTypeCodes = Get-ObjectPropertyValue -InputObject $NamingConvention -PropertyName 'resourceTypeCodes' -DefaultValue @{}
$resourceGroupTypeCode = [string](Get-ObjectPropertyValue -InputObject $resourceTypeCodes -PropertyName 'resourceGroups' -DefaultValue $resourceAbbreviations.resourceGroups)
$templateSpecTypeCode = [string](Get-ObjectPropertyValue -InputObject $resourceTypeCodes -PropertyName 'templateSpecs' -DefaultValue $resourceAbbreviations.templateSpecs)

if ([string]::IsNullOrWhiteSpace($ResourceGroupName)) {
    $ResourceGroupName = New-ConventionName `
        -Components $components `
        -Delimiter $delimiter `
        -ResourceTypeCode $resourceGroupTypeCode `
        -Purpose 'operations' `
        -LocationAbbreviation $locationAbbr `
        -Workload $workload `
        -Environment $environment `
        -Freeform1 $freeform1 `
        -Freeform2 $freeform2
}
Write-Verbose "Resource group: $ResourceGroupName"

# Build collection of template specs to create
$templateSpecs = @()

if ($createSharedServices) {
    $templateSpecs += @{
        Purpose = 'shared-services'
        DisplayName = 'AVD Shared Services'
        Description = 'Deploys or adopts shared AVD workspace, feed and global Private Link, Key Vault, monitoring, and FSLogix backup resources'
        TemplateFile = Join-Path $PSScriptRoot -ChildPath '..\deployments\sharedServices\sharedServices.json'
        UiFormDefinition = Join-Path $PSScriptRoot -ChildPath '..\deployments\sharedServices\uiFormDefinition.json'
    }
}

if ($createNetwork) {
    $templateSpecs += @{
        Purpose = 'networking'
        DisplayName = 'AVD Network Spoke'
        Description = 'Deploys the networking components to support Azure Virtual Desktop'
        TemplateFile = Join-Path $PSScriptRoot -ChildPath '..\deployments\networking\networking.json'
        UiFormDefinition = Join-Path $PSScriptRoot -ChildPath '..\deployments\networking\uiFormDefinition.json'
    }
}

if ($createCustomImage) {
    $templateSpecs += @{
        Purpose = 'custom-image'
        DisplayName = 'AVD Custom Image'
        Description = 'Generates a custom image for Azure Virtual Desktop'
        TemplateFile = Join-Path -Path $PSScriptRoot -ChildPath '..\deployments\imageBuild\imageBuild.json'
        UiFormDefinition = Join-Path -Path $PSScriptRoot -ChildPath '..\deployments\imageBuild\uiFormDefinition.json'
    }
}

if ($createImageManagement) {
    $templateSpecs += @{
        Purpose = 'image-management'
        DisplayName = 'AVD Image Management'
        Description = 'Deploys the image management resources for Azure Virtual Desktop'
        TemplateFile = Join-Path -Path $PSScriptRoot -ChildPath '..\deployments\imageManagement\imageManagement.json'
        UiFormDefinition = Join-Path -Path $PSScriptRoot -ChildPath '..\deployments\imageManagement\uiFormDefinition.json'
    }
}

if ($createHostPool) {
    $templateSpecs += @{
        Purpose = 'hostpool'
        DisplayName = 'AVD Host Pool'
        Description = 'Orchestrates AVD Shared Services and a standard Azure Virtual Desktop host pool'
        TemplateFile = Join-Path -Path $PSScriptRoot -ChildPath '..\deployments\hostpools\hostpool.json'
        UiFormDefinition = Join-Path -Path $PSScriptRoot -ChildPath '..\deployments\hostpools\uiFormDefinition.json'
    }
}

if ($createHostPoolPoc) {
    $templateSpecs += @{
        Purpose = 'hostpool-poc'
        DisplayName = 'AVD Standard PoC'
        Description = 'Deploys a disposable standard-management Azure Virtual Desktop demo with a standalone NAT-backed virtual network'
        TemplateFile = Join-Path -Path $PSScriptRoot -ChildPath '..\deployments\hostpoolPoc\hostpoolPoc.json'
        UiFormDefinition = Join-Path -Path $PSScriptRoot -ChildPath '..\deployments\hostpoolPoc\uiFormDefinition.json'
    }
}

if ($createAutomatedHostPool) {
    $templateSpecs += @{
        Purpose = 'automated-hostpool'
        DisplayName = 'AVD Automated Host Pool'
        Description = 'Orchestrates AVD Shared Services and an Azure Commercial pooled host pool with automated session host management'
        TemplateFile = Join-Path -Path $PSScriptRoot -ChildPath '..\deployments\automatedHostPools\automatedHostPool.json'
        UiFormDefinition = Join-Path -Path $PSScriptRoot -ChildPath '..\deployments\automatedHostPools\uiFormDefinition.json'
    }
}

if ($CreateAddOns) {
    $addOnCatalog = @(
        @{ Purpose = 'run-commands-on-vms'; PreserveLegacyWithoutWorkload = $true; DisplayName = 'Run Commands on VMs'; Description = 'Run scripts on Virtual Machines'; FolderName = 'runCommandsOnVms' },
        @{ Purpose = 'update-storage-account-key-on-session-hosts'; PreserveLegacyWithoutWorkload = $true; DisplayName = 'AVD Update Storage Account Key on Session Hosts'; Description = 'Update FSLogix Storage Account Key on Session Hosts'; FolderName = 'updateStorageAccountKeyOnSessionHosts' },
        @{ Purpose = 'fslogix-storage'; DisplayName = 'AVD FSLogix Storage'; Description = 'Deploys standalone Azure Files or Azure NetApp Files storage for FSLogix profile containers'; FolderName = 'fslogixStorage' },
        @{ Purpose = 'fslogix-profile-management'; DisplayName = 'AVD FSLogix Profile Management'; Description = 'Deploys scheduled cleanup of expired FSLogix profiles in Azure Files using a managed-identity Function App'; FolderName = 'fslogixProfileManagement' },
        @{ Purpose = 'image-validation'; DisplayName = 'AVD Image Validation'; Description = 'Deploys image-validation Function App infrastructure, CMK-protected runtime storage, and a validation VM Template Spec'; FolderName = 'imageValidation' },
        @{ Purpose = 'storage-quota-manager'; DisplayName = 'AVD Storage Quota Manager'; Description = 'Automatically monitors and adjusts Azure Files file share quotas for FSLogix profile storage across v1, v2, and pay-as-you-go configurations'; FolderName = 'storageQuotaManager' },
        @{ Purpose = 'session-host-replacer'; DisplayName = 'AVD Session Host Replacer'; Description = 'Automatically replaces aging or outdated session hosts based on configurable lifecycle policies'; FolderName = 'sessionHostReplacer' }
        @{ Purpose = 'session-hosts'; DisplayName = 'AVD Session Hosts'; Description = 'Deploys AVD session hosts into an existing host pool resource group. Can be used standalone via the portal or as the Session Host Replacer deployment template'; FolderName = 'sessionHosts' }
        @{ Purpose = 'session-host-policy'; DisplayName = 'AVD Session Host Policy'; Description = 'Assigns reusable Azure Policy capabilities, including VM Applications, to a dedicated session-host resource group'; FolderName = 'sessionHostPolicy' }
        @{ Purpose = 'alerts'; DisplayName = 'AVD Alerts'; Description = 'Deploys Azure Monitor alerts for Azure Virtual Desktop'; FolderName = 'avdAlerts' }
        @{ Purpose = 'm365-route-table-updater'; DisplayName = 'M365 Route Table Updater'; Description = 'Keeps an Azure route table current with Microsoft 365 IP ranges using an Azure Automation runbook'; FolderName = 'updateRouteTableWithM365Routes'; NotSupportedInAirGapped = $true }
        @{ Purpose = 'avd-hybrid'; DisplayName = 'AVD Hybrid (Azure Arc)'; Description = 'Deploys an AVD Hybrid control plane with managed identity, Reader RBAC on a dedicated Azure Arc session-host resource group, and optional CloudDeviceExtension onboarding'; FolderName = 'avdHybrid'; NotSupportedInAirGapped = $true }
    )

    if ($addOnsSupplied) {
        $blockedAddOns = @($addOnCatalog | Where-Object { $_.NotSupportedInAirGapped -and $_.Purpose -in $AddOns })
        if ($isAirGappedCloud -and $blockedAddOns.Count -gt 0) {
            $blockedNames = ($blockedAddOns.Purpose) -join ', '
            $blockedVerb = if ($blockedAddOns.Count -eq 1) { 'is' } else { 'are' }
            throw "$blockedNames $blockedVerb not supported in this cloud. Nothing has been published."
        }
        $unsupported = @($AddOns | Where-Object { [string]::IsNullOrWhiteSpace($_) -or $_ -notin $addOnCatalog.Purpose })
        if ($unsupported.Count -gt 0) {
            $invalidNames = ($unsupported | ForEach-Object { if ([string]::IsNullOrWhiteSpace($_)) { '<empty>' } else { $_ } }) -join ', '
            throw "Unsupported -AddOns names: $invalidNames. Supported names: $($addOnCatalog.Purpose -join ', '). Nothing has been published."
        }
        $addOnCatalog = @($addOnCatalog | Where-Object { $_.Purpose -in $AddOns })
    }
    elseif ($isAirGappedCloud) {
        $skippedAddOns = @($addOnCatalog | Where-Object { $_.NotSupportedInAirGapped })
        foreach ($skipped in $skippedAddOns) {
            Write-Host "Skipping $($skipped.DisplayName): not supported in this cloud."
        }
        $addOnCatalog = @($addOnCatalog | Where-Object { -not $_.NotSupportedInAirGapped })
    }

    foreach ($addOn in $addOnCatalog) {
        $templateSpecs += @{
            Purpose = $addOn.Purpose
            PreserveLegacyWithoutWorkload = $addOn.PreserveLegacyWithoutWorkload
            DisplayName = $addOn.DisplayName
            Description = $addOn.Description
            TemplateFile = Join-Path -Path $PSScriptRoot -ChildPath "..\deployments\add-ons\$($addOn.FolderName)\main.json"
            UiFormDefinition = Join-Path -Path $PSScriptRoot -ChildPath "..\deployments\add-ons\$($addOn.FolderName)\uiFormDefinition.json"
        }
    }
}

# Serialize and check every complete request before any Azure writes.
foreach ($templateSpec in $templateSpecs) {
    if ([string]::IsNullOrWhiteSpace([string]$templateSpec.Purpose)) {
        throw "Template Spec '$($templateSpec.DisplayName)' has no publishing purpose. Check its catalog entry in tools\New-TemplateSpecs.ps1. Nothing has been published."
    }
    $package = New-DeduplicatedTemplateSpecPackage -TemplateFile $templateSpec.TemplateFile -FormFile $templateSpec.UiFormDefinition -Location $Location
    $publication = Get-TemplateSpecPublicationPlan -Package $package -Location $Location
    $templateSpec.Publication = $publication
    $templateSpec.DeduplicatedPayloadBytes = $package.PayloadBytes
    $templateSpec.DeduplicatedArtifactCount = $package.Artifacts.Count
    $budgetedBytes = $publication.PayloadBytes + 16384
    Write-Verbose ("{0}: filtered inline {1:N1} KB; deduplicated candidate {2:N1} KB; savings {3:N1} KB." -f $templateSpec.DisplayName, ($package.OriginalPayloadBytes / 1000), ($package.PayloadBytes / 1000), (($package.OriginalPayloadBytes - $package.PayloadBytes) / 1000))
    if ($budgetedBytes -gt 2000000) {
        throw ("{0}: complete request plus safety reserve is {1:N3} KB, exceeding the 2,000 KB budget. Nothing has been published." -f $templateSpec.DisplayName, ($budgetedBytes / 1000))
    }
    $templateSpecWorkload = if (-not $namingConventionSupplied -and $templateSpec.PreserveLegacyWithoutWorkload) { '' } else { $workload }
    $templateSpec.Name = New-ConventionName `
        -Components $components -Delimiter $delimiter -ResourceTypeCode $templateSpecTypeCode `
        -Purpose $templateSpec.Purpose -LocationAbbreviation $locationAbbr -Workload $templateSpecWorkload `
        -Environment $environment -Freeform1 $freeform1 -Freeform2 $freeform2
    if (-not [string]::IsNullOrEmpty($TemplateSpecNameSuffix)) {
        $templateSpec.Name += "-$TemplateSpecNameSuffix"
    }
    if ($templateSpec.Name.Length -gt 90) {
        throw "Template Spec name '$($templateSpec.Name)' exceeds 90 characters."
    }
}

if ($templateSpecs.Count -eq 0) {
    throw 'No Template Specs selected. Enable a create flag or select at least one add-on.'
}
$resourceGroupExists = $null -ne (Get-AzResourceGroup -ErrorAction Stop | Where-Object { $_.ResourceGroupName -eq $ResourceGroupName })
if (-not $resourceGroupExists) {
    if ($PSCmdlet.ShouldProcess($ResourceGroupName, 'Create Template Spec resource group')) {
        New-AzResourceGroup -Name $ResourceGroupName -Location $Location -ErrorAction Stop | Out-Null
        $resourceGroupExists = $true
    }
}
$existingTemplateSpecs = @()
if ($resourceGroupExists) {
    $existingTemplateSpecs = @(Get-AzTemplateSpec -ResourceGroupName $ResourceGroupName -ErrorAction Stop | ForEach-Object { $_ })
}

$publishedCount = 0
foreach ($templateSpec in $templateSpecs) {
    $existing = @($existingTemplateSpecs | Where-Object { $_.Name -eq $templateSpec.Name })
    if ($existing.Count -gt 0 -and $existing[0].Location -ine $Location) {
        throw "Existing Template Spec '$($templateSpec.Name)' is in '$($existing[0].Location)', not '$Location'. Use its existing location or a different test name."
    }
    $version = '1.0.0'
    $recreateExisting = $ResetVersions -and $existing.Count -gt 0
    if ($existing.Count -gt 0) {
        if (-not $ResetVersions) {
            $existingWithVersions = Get-AzTemplateSpec -ResourceGroupName $ResourceGroupName -Name $templateSpec.Name -ErrorAction Stop
            $versions = @($existingWithVersions.Versions)
            $latestVersion = $null
            $latestVersionName = ''
            foreach ($item in $versions) {
                $parsedVersion = $null
                if (-not [version]::TryParse([string]$item.Name, [ref]$parsedVersion)) {
                    throw "Cannot select the latest numeric Template Spec version: '$($item.Name)' for '$($templateSpec.Name)' is non-numeric."
                }
                if ($null -eq $latestVersion -or $parsedVersion -gt $latestVersion) {
                    $latestVersion = $parsedVersion
                    $latestVersionName = [string]$item.Name
                }
            }
            if ($null -ne $latestVersion) {
                $version = if ($incrementVersion) { "$($latestVersion.Major + 1).0.0" } else { $latestVersionName }
            }
        }
    }
    $parent = [ordered]@{
        location = $Location
        properties = [ordered]@{ displayName = $templateSpec.DisplayName; description = $templateSpec.Description }
    }
    if ($existing.Count -gt 0 -and $null -ne $existing[0].Tags) {
        $parent.tags = $existing[0].Tags
    }
    $resourceId = '/subscriptions/{0}/resourceGroups/{1}/providers/Microsoft.Resources/templateSpecs/{2}' -f `
        $Context.Subscription.Id, [Uri]::EscapeDataString($ResourceGroupName), [Uri]::EscapeDataString($templateSpec.Name)
    $publication = $templateSpec.Publication
    if ($publication.Packaging -eq 'Deduplicated') {
        Write-Warning "$($templateSpec.Name)/$version requires linked-artifact packaging. Deployment-history Portal Redeploy may not resolve artifacts; deploy again from this Template Spec version if needed."
    }
    $status = if ($WhatIfPreference) { 'Preview' } else { 'Skipped' }
    $publishAction = if ($recreateExisting) { "Delete Template Spec and all its versions, then recreate in $cloud" } else { "Publish Template Spec in $cloud" }
    if ($PSCmdlet.ShouldProcess("$($templateSpec.Name)/$version", $publishAction)) {
        $retriedWithDeduplication = Publish-TemplateSpec -ResourceId $resourceId -Version $version `
            -ParentPayload (ConvertTo-Json -InputObject $parent -Depth 100) -VersionPayload $publication.Payload `
            -DeduplicatedRetryPayload $publication.DeduplicatedRetryPayload -RecreateExisting:$recreateExisting
        if ($retriedWithDeduplication) {
            $publication.Packaging = 'Deduplicated'
            $publication.PayloadBytes = $templateSpec.DeduplicatedPayloadBytes
            $publication.ArtifactCount = $templateSpec.DeduplicatedArtifactCount
        }
        $publishedCount++
        $status = 'Published'
    }
    $budgetedBytes = $publication.PayloadBytes + 16384
    $remainingBytes = 2000000 - $budgetedBytes
    $packaging = $publication.Packaging
    if ($publication.ArtifactCount -gt 0) {
        $packaging += " ($($publication.ArtifactCount) linked)"
    }
    Write-Output ("{0} {1}/{2} | {3} | {4:N1}/2,000 KB checked; {5:N1} KB free." -f $status, $templateSpec.Name, $version, $packaging, ($budgetedBytes / 1000), ($remainingBytes / 1000))
    if ($remainingBytes -le 200000) {
        $sizeMessage = "$($templateSpec.Name)/$version is approaching the Template Spec size limit (10% headroom or less)."
        if ($publication.Packaging -eq 'Deduplicated') {
            Write-Warning $sizeMessage
        }
        else {
            Write-Verbose $sizeMessage
        }
    }
}
if ($WhatIfPreference) {
    Write-Output 'WhatIf complete. No resources were created or published.'
}
else {
    Write-Output "Published $publishedCount Template Spec version(s) in '$ResourceGroupName'."
}