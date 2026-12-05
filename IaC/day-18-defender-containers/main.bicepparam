using 'main.bicep'

// Standard turns the plan on. Set to 'Free' at Day 30 (or earlier if the forecast requires) to turn it off.
param planTier = 'Standard'
param enableAgentlessVmScanning = true
