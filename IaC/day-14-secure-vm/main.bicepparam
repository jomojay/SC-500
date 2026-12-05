using 'main.bicep'

// No secrets in this file. A public key is not a secret.
param sshPublicKey = '<paste the contents of ~/.ssh/id_ed25519.pub>'

param vmName = 'vm-sc500-conv01'
param vmSize = 'Standard_B2als_v2'

// Feature switches (all free; the VM itself is the only hourly cost, about USD 0.042/hour)
param enableEncryptionAtHost = true   // needs the EncryptionAtHost feature registered (guide step 0.3)
param deployBastionDeveloper = true   // free SKU
param enableJit = true                // needs Defender for Servers Plan 2 (guide step 0.4)
param jitMaxDuration = 'PT1H'
param installMachineConfiguration = true
