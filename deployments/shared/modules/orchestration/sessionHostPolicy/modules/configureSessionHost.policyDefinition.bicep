metadata name = 'Session host configuration policy definition'
metadata description = 'Defines session-host initialization Run Command policy.'

// Defines a subscription DeployIfNotExists policy for the session-host initialization
// Run Command; partition expansion is a separate policy.

targetScope = 'subscription'

// Renaming/removing policy parameters requires a new definition, not an in-place update.
@description('Optional. Name of the subscription policy definition for the canonical Profile/Office account contract.')
param policyDefinitionName string = 'avdSessionHostConfiguration-ProfileAccounts-DeployIfNotExists'
@description('Optional. Display name stored on the subscription policy definition.')
param policyDefinitionDisplayName string = 'Configure automated AVD session host virtual machines'
@description('Optional. Description stored on the subscription policy definition; does not change its policy rule.')
param policyDefinitionDescription string = 'Deploys a VM Run Command that configures the time zone, enables time zone redirection, and optionally configures FSLogix.'

var configureSessionHostTemplate = loadJsonContent('templates/RunCommand/ConfigureSessionHost.json')

resource policyDefinition 'Microsoft.Authorization/policyDefinitions@2024-05-01' = {
  name: policyDefinitionName
  properties: {
    description: policyDefinitionDescription
    displayName: policyDefinitionDisplayName
    mode: 'All'
    metadata: {
      category: 'Azure Virtual Desktop'
      solution: 'Automated AVD Host Pools'
      component: 'Session Host Governance'
      version: '2.0.0'
    }
    parameters: {
      effect: {
        type: 'String'
        allowedValues: [
          'DeployIfNotExists'
          'Disabled'
        ]
        defaultValue: 'DeployIfNotExists'
        metadata: {
          displayName: 'Effect'
          description: 'Enable or disable FSLogix Run Command deployment.'
        }
      }
      runCommandName: {
        type: 'String'
        defaultValue: 'ConfigureSessionHost'
        metadata: {
          displayName: 'Run Command name'
        }
      }
      timeZone: {
        type: 'String'
        defaultValue: 'Eastern Standard Time'
        metadata: {
          displayName: 'Windows time zone'
        }
      }
      configureFSLogix: {
        type: 'Boolean'
        defaultValue: false
        metadata: {
          displayName: 'Configure FSLogix'
        }
      }
      enableCloudKerberosTicketRetrieval: {
        type: 'Boolean'
        defaultValue: false
        metadata: {
          displayName: 'Enable Microsoft Entra Kerberos ticket retrieval'
          description: 'Allow Entra-joined session hosts to retrieve Microsoft Entra Kerberos TGTs at logon, independently of FSLogix storage authentication.'
        }
      }
      identitySolution: {
        type: 'String'
        allowedValues: [
          'ActiveDirectoryDomainServices'
          'EntraDomainServices'
          'EntraKerberos-CloudOnly'
          'EntraKerberos-Hybrid'
          'EntraId'
        ]
        defaultValue: 'EntraKerberos-CloudOnly'
        metadata: {
          displayName: 'Identity solution'
          description: 'SMB authentication mode. EntraId uses protected storage account keys.'
        }
      }
      fslogixStorageService: {
        type: 'String'
        allowedValues: [
          'AzureFiles'
          'AzureNetAppFiles'
        ]
        defaultValue: 'AzureFiles'
        metadata: {
          displayName: 'FSLogix storage service'
        }
      }
      fslogixContainerType: {
        type: 'String'
        allowedValues: [
          'CloudCacheProfileContainer'
          'CloudCacheProfileOfficeContainer'
          'ProfileContainer'
          'ProfileOfficeContainer'
        ]
        defaultValue: 'ProfileContainer'
        metadata: {
          displayName: 'FSLogix container type'
        }
      }
      fslogixLocalProfileStorageAccountResourceIds: {
        type: 'Array'
        defaultValue: []
        metadata: {
          displayName: 'Local Azure Files storage account resource IDs'
        }
      }
      fslogixRemoteProfileStorageAccountResourceIds: {
        type: 'Array'
        defaultValue: []
        metadata: {
          displayName: 'Remote Azure Files storage account resource IDs'
        }
      }
      fslogixLocalOfficeStorageAccountResourceIds: {
        type: 'Array'
        defaultValue: []
        metadata: {
          displayName: 'Local Office Azure Files storage account resource IDs'
          description: 'Distinct Office accounts paired with local Profile accounts in shard order.'
        }
      }
      fslogixRemoteOfficeStorageAccountResourceIds: {
        type: 'Array'
        defaultValue: []
        metadata: {
          displayName: 'Remote Office Azure Files storage account resource IDs'
          description: 'Distinct Office accounts paired with remote Profile accounts in shard order.'
        }
      }
      fslogixLocalNetAppServerFqdns: {
        type: 'Array'
        defaultValue: []
        metadata: {
          displayName: 'Local Azure NetApp Files SMB server FQDNs'
        }
      }
      fslogixRemoteNetAppServerFqdns: {
        type: 'Array'
        defaultValue: []
        metadata: {
          displayName: 'Remote Azure NetApp Files SMB server FQDNs'
        }
      }
      fslogixOSSGroups: {
        type: 'Array'
        defaultValue: []
        metadata: {
          displayName: 'FSLogix object-specific settings groups'
        }
      }
      profileSizeInMBs: {
        type: 'Integer'
        defaultValue: 30000
        metadata: {
          displayName: 'Profile container size in MB'
        }
      }
    }
    policyRule: {
      if: {
        allOf: [
          {
            field: 'type'
            equals: 'Microsoft.Compute/virtualMachines'
          }
        ]
      }
      then: {
        effect: '[parameters(\'effect\')]'
        details: {
          type: 'Microsoft.Compute/virtualMachines/runCommands'
          name: '[concat(field(\'name\'), \'/\', parameters(\'runCommandName\'))]'
          evaluationDelay: 'AfterProvisioningSuccess'
          roleDefinitionIds: [
            '/providers/Microsoft.Authorization/roleDefinitions/9980e02c-c2be-4d73-94e8-173b1dc7cf3c'
          ]
          // Compliance checks successful provisioning of this named command, not a script version.
          existenceCondition: {
            field: 'Microsoft.Compute/virtualMachines/runCommands/provisioningState'
            equals: 'Succeeded'
          }
          deployment: {
            properties: {
              mode: 'Incremental'
              parameters: {
                configureFSLogix: {
                  value: '[parameters(\'configureFSLogix\')]'
                }
                fslogixContainerType: {
                  value: '[parameters(\'fslogixContainerType\')]'
                }
                fslogixLocalProfileStorageAccountResourceIds: {
                  value: '[parameters(\'fslogixLocalProfileStorageAccountResourceIds\')]'
                }
                fslogixLocalOfficeStorageAccountResourceIds: {
                  value: '[parameters(\'fslogixLocalOfficeStorageAccountResourceIds\')]'
                }
                fslogixLocalNetAppServerFqdns: {
                  value: '[parameters(\'fslogixLocalNetAppServerFqdns\')]'
                }
                fslogixOSSGroups: {
                  value: '[parameters(\'fslogixOSSGroups\')]'
                }
                fslogixRemoteProfileStorageAccountResourceIds: {
                  value: '[parameters(\'fslogixRemoteProfileStorageAccountResourceIds\')]'
                }
                fslogixRemoteOfficeStorageAccountResourceIds: {
                  value: '[parameters(\'fslogixRemoteOfficeStorageAccountResourceIds\')]'
                }
                fslogixRemoteNetAppServerFqdns: {
                  value: '[parameters(\'fslogixRemoteNetAppServerFqdns\')]'
                }
                fslogixStorageService: {
                  value: '[parameters(\'fslogixStorageService\')]'
                }
                identitySolution: {
                  value: '[parameters(\'identitySolution\')]'
                }
                enableCloudKerberosTicketRetrieval: {
                  value: '[parameters(\'enableCloudKerberosTicketRetrieval\')]'
                }
                location: {
                  value: '[field(\'location\')]'
                }
                profileSizeInMBs: {
                  value: '[parameters(\'profileSizeInMBs\')]'
                }
                runCommandName: {
                  value: '[parameters(\'runCommandName\')]'
                }
                timeZone: {
                  value: '[parameters(\'timeZone\')]'
                }
                virtualMachineName: {
                  value: '[field(\'name\')]'
                }
              }
              template: configureSessionHostTemplate
            }
          }
        }
      }
    }
  }
}

@description('Resource ID of the subscription policy definition created by this module.')
output policyDefinitionResourceId string = policyDefinition.id
