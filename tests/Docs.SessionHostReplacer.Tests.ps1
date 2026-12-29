BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $shrRoot = Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer'
}

Describe 'Session Host Replacer documentation contracts' {
    It 'uses native invocation outcomes for idle-aware timer alert examples' {
        $guide = Get-Content (Join-Path $repoRoot 'docs\add-ons\session-host-replacer\monitor.md') -Raw
        $timerSections = [regex]::Match($guide, '(?s)## 2\. Timer Failures(.*?)## Avoid Alerting').Groups[1].Value
        $timerSections | Should -Match 'requests'
        $timerSections | Should -Match 'session-host-replacer-worker'
        $timerSections | Should -Match 'InvocationKey'
        $timerSections | Should -Match 'duration \* 1ms'
        $timerSections | Should -Not -Match 'message contains "SHR_TIMER'
        $timerSections | Should -Match 'successful idle'
    }

    It 'documents script scheduling without a retired Template Spec link' {
        foreach ($path in @('docs\add-ons\session-host-replacer\README.md', 'deployments\add-ons\sessionHostReplacer\README.md')) {
            $documentation = Get-Content -LiteralPath (Join-Path $repoRoot $path) -Raw
            $documentation | Should -Not -Match '[/\\]sessionHostMaintenance[/\\]'
            foreach ($scriptName in @('Start-SessionHostMaintenanceReplacement.ps1', 'Set-SessionHostMaintenanceMode.ps1')) {
                $documentation | Should -Match ([regex]::Escape($scriptName))
            }
        }
    }

    It 'keeps the Session Host Replacer README short and links to the focused guides' {
        $readme = Get-Content -LiteralPath (Join-Path $repoRoot 'deployments\add-ons\sessionHostReplacer\README.md') -Raw
        ($readme -split "`r?`n").Count | Should -BeLessThan 401
        ($readme -split "`r?`n").Count | Should -BeLessThan 81
        $readme | Should -Match '\[networking guide\]\(\.\./\.\./\.\./docs/add-ons/session-host-replacer/plan\.md\)'
        $readme | Should -Match '\[configuration reference\]\(\.\./\.\./\.\./docs/add-ons/session-host-replacer/reference\.md\)'
        $readme | Should -Match 'logAnalyticsWorkspaceResourceId'
        $readme | Should -Match 'deployWorkbook'

        $removedAnchors = @(
            '1-managed-identity-for-function-app',
            '2-grant-graph-api-permissions-to-managed-identity',
            '4-network-requirements-for-zero-trust-networking',
            'scaling-plan-exclusion-contract',
            'pilot-image-selection-and-promotion',
            'recover-a-stopped-operation',
            'trace-one-replacement-cycle',
            'test-the-workspace-scoped-workbook',
            'roll-back-to-shutdown-retention-hosts',
            'two-timer-operations',
            'replacement-modes',
            'troubleshooting',
            'automatic-recovery-of-a-rejected-template-submission',
            'correcting-a-wrong-session-host-template-spec'
        )
        $markdownFiles = git -C $repoRoot ls-files -- '*.md'
        foreach ($markdownFile in $markdownFiles) {
            $content = Get-Content -LiteralPath (Join-Path $repoRoot $markdownFile) -Raw
            foreach ($anchor in $removedAnchors) {
                $content | Should -Not -Match ("README\.md#" + [regex]::Escape($anchor))
            }
        }
    }
}
