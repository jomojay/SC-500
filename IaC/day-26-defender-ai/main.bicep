// Day 26 - Defender for AI Services plan (subscription scope), as code.
// Enable:   az deployment sub create -l eastus2 -n d26-defender-ai -f main.bicep
// Disable:  az deployment sub create -l eastus2 -n d26-defender-ai-off -f main.bicep -p aiPlanEnabled=false   (Day 30)
// Defender CSPM is NOT managed here on purpose: Day 19 enabled it with its extensions, and redeploying the
// CloudPosture pricing without the full extension list could switch those extensions off.
targetScope = 'subscription'

@description('true = Defender for AI Services (Standard, 30-day trial capped at 75B tokens). false = Free (plan off).')
param aiPlanEnabled bool = true

@description('Show the suspicious prompt and response text in AI alerts. Synthetic data only in this lab.')
param promptEvidence bool = true

resource aiPlan 'Microsoft.Security/pricings@2024-01-01' = {
  name: 'AI'
  properties: {
    pricingTier: aiPlanEnabled ? 'Standard' : 'Free'
    extensions: aiPlanEnabled
      ? [
          {
            name: 'AIPromptEvidence'
            isEnabled: promptEvidence ? 'True' : 'False'
          }
        ]
      : []
  }
}

output aiPlanTier string = aiPlan.properties.pricingTier
