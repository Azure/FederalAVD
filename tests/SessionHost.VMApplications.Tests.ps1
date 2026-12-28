BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $PSScriptRoot 'NamingTestHelpers.ps1')
    $policyDirectory = Join-Path $repoRoot 'deployments\shared\modules\orchestration\sessionHostPolicy'
    $typeSource = Get-Content -LiteralPath (Join-Path $policyDirectory 'vmApplicationTypes.bicep') -Raw
    $orchestration = Get-Content -LiteralPath (Join-Path $policyDirectory 'vmApplications.bicep') -Raw
    $assignment = Get-Content -LiteralPath (Join-Path $policyDirectory 'modules\vmApplicationsAssignment.bicep') -Raw
}

Describe 'VM Application policy failure handling' {
    It 'makes the public flag optional and requires it at the policy assignment boundary' {
        $typeSource | Should -Match 'treatFailureAsDeploymentFailure:\s*bool\?'
        $assignment | Should -Match 'treatFailureAsDeploymentFailure:\s*bool\s'
        $orchestration | Should -Match 'vmApplications:\s*configurationIsValid\s*\?\s*normalizedVmApplications\s*:\s*\[\]'
        $assignment | Should -Match '(?s)galleryApplications:\s*\{\s*value:\s*vmApplications'
    }

    It 'evaluates the production normalization with omitted, false, and true flags' {
        $match = [regex]::Match($orchestration, '(?s)var normalizedVmApplications = map\(vmApplications, app => \{.*?\}\)')
        $match.Success | Should -BeTrue
        $fixture = @"
targetScope = 'local'
var vmApplications = [
  {
    packageReferenceId: 'omitted'
    order: 1
  }
  {
    packageReferenceId: 'false'
    order: 2
    treatFailureAsDeploymentFailure: false
  }
  {
    packageReferenceId: 'true'
    order: 3
    treatFailureAsDeploymentFailure: true
  }
]
$($match.Value)
output encodedResults string = base64(string({ applications: normalizedVmApplications }))
"@
        $fixturePath = Join-Path $TestDrive 'vm-application-normalization.bicep'
        [IO.File]::WriteAllText($fixturePath, $fixture)
        $result = Invoke-TestNamingVectors -TemplateFile $fixturePath
        $result.applications.value[0].treatFailureAsDeploymentFailure | Should -BeTrue
        $result.applications.value[1].treatFailureAsDeploymentFailure | Should -BeFalse
        $result.applications.value[2].treatFailureAsDeploymentFailure | Should -BeTrue
        @($result.applications.value.packageReferenceId) | Should -Be @('omitted', 'false', 'true')
    }

    It 'compiles normalization and passes it to the policy assignment in both entry templates' {
        foreach ($path in @(
            'deployments\automatedHostPools\automatedHostPool.json'
            'deployments\add-ons\sessionHostPolicy\main.json'
        )) {
            $arm = Get-Content -LiteralPath (Join-Path $repoRoot $path) -Raw
            $arm | Should -Match '"normalizedVmApplications":\s*"\[map\(parameters\(''vmApplications''\)'
            $arm | Should -Match 'coalesce\(tryGet\(lambdaVariables\(''app''\), ''treatFailureAsDeploymentFailure''\), true\(\)\)'
            $arm.Contains("variables('normalizedVmApplications')") | Should -BeTrue
        }
    }

    It 'offers the recommended true choice first in both schema-compatible grid columns' {
        foreach ($path in @(
            'deployments\automatedHostPools\uiFormDefinition.json'
            'deployments\add-ons\sessionHostPolicy\uiFormDefinition.json'
        )) {
            $form = Get-Content -LiteralPath (Join-Path $repoRoot $path) -Raw
            $column = [regex]::Match($form, '(?s)"id":\s*"treatFailureAsDeploymentFailure".*?"allowedValues":\s*\[(.*?)\]').Groups[1].Value
            $column | Should -Not -BeNullOrEmpty
            $options = "[$column]" | ConvertFrom-Json
            $options[0].label | Should -Be 'Yes (recommended)'
            $options[0].value | Should -BeTrue
            $options[1].value | Should -BeFalse
            $form | Should -Match '"header":\s*"Fail VM provisioning if the app fails \(recommended\)"'
        }
    }
}
