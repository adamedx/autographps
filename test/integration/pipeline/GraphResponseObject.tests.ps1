# Copyright 2023, Adam Edwards
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

if ( ! ( & $psscriptroot/../../IsIntegrationTestRun.ps1 ) ) {
    return
}

Describe "The GraphResponseObject type" {

    Set-StrictMode -Version 2

    Context "When the pipeline processes a GraphResponseObject type" {
        BeforeAll {
            Connect-GraphApi -Connection $global:__IntegrationTestGraphConnection | out-null
            $thisTestInstanceId = New-Guid | select -expandproperty guid

            $appTags = $global:__IntegrationTestInfo.TestRunId, $thisTestInstanceId, '__IntegrationTest__'
        }

        It "should successfully pipe a GraphResponseObject from New-GraphApplication to Remove-GraphItem" {
            $testAppName = 'SimpleTestAppToDelete' + $thisTestInstanceId
            $newApp = New-GraphApplication -Name $testAppName -Tags $appTags
            $newApp.DisplayName | Should Be $testAppName
            Get-GraphApplication $newApp.AppId | Should Not Be $null

            # Microsoft Graph application operations are eventually consistent,
            # so a DELETE issued immediately after creation can return 404
            # before the creation has replicated, and a deletion may not be
            # visible to subsequent GETs for a short time. Retry/tolerate
            # accordingly rather than racing the directory service.
            $deleteSucceeded = $false
            $deleteAttempts = 0
            while ( ! $deleteSucceeded -and $deleteAttempts -lt 6 ) {
                $deleteAttempts++
                try {
                    $newApp | Remove-GraphItem -erroraction stop
                    $deleteSucceeded = $true
                } catch {
                    if ( ! ( $_.exception.message -match 'ResourceNotFound|404' ) ) {
                        throw
                    }

                    # The resource may already be gone -- or the delete may not
                    # have taken effect yet; check and retry if it still exists.
                    Start-Sleep -Seconds 3
                    if ( ! (Get-GraphApplication $newApp.AppId -erroraction silentlycontinue) ) {
                        $deleteSucceeded = $true
                    }
                }
            }

            $deleteSucceeded | Should Be $true

            # Poll until the deletion is visible (bounded wait for eventual consistency)
            $appIsGone = $false
            $deleteVisibilityDeadline = (Get-Date).AddSeconds(60)
            while ( (Get-Date) -lt $deleteVisibilityDeadline ) {
                if ( ! (Get-GraphApplication $newApp.AppId -erroraction silentlycontinue) ) {
                    $appIsGone = $true
                    break
                }

                Start-Sleep -Seconds 2
            }

            $appIsGone | Should Be $true
        }

        AfterAll {
            # Tolerate resources that are already deleted -- the test itself may
            # have deleted them, and re-deleting returns 404.
            try {
                Get-GraphApplication -Tags $thisTestInstanceId | Remove-GraphItem -erroraction stop
            } catch {
                if ( ! ( $_.exception.message -match 'ResourceNotFound|404' ) ) {
                    throw
                }
            }
        }
    }
}
