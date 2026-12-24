class CrmProvider {
  const CrmProvider({
    required this.id,
    required this.label,
    required this.url,
    required this.logoAsset,
  });

  final String id;
  final String label;
  final String url;
  final String logoAsset;
}

const crmProviders = <CrmProvider>[
  CrmProvider(
    id: 'sage',
    label: 'Sage',
    url: 'https://www.sage.com',
    logoAsset: 'public/crm/crm-sage.png',
  ),
  CrmProvider(
    id: 'salesforce',
    label: 'Salesforce',
    url: 'https://login.salesforce.com',
    logoAsset: 'public/crm/crm-salesforce.png',
  ),
  CrmProvider(
    id: 'zoho',
    label: 'Zoho',
    url: 'https://crm.zoho.com',
    logoAsset: 'public/crm/crm-zoho.png',
  ),
  CrmProvider(
    id: 'odoo',
    label: 'Odoo',
    url: 'https://www.odoo.com/app/crm',
    logoAsset: 'public/crm/crm-odoo.png',
  ),
  CrmProvider(
    id: 'hubspot',
    label: 'HubSpot',
    url: 'https://app.hubspot.com/contacts',
    logoAsset: 'public/crm/crm-hubspot.png',
  ),
];

CrmProvider? crmProviderById(String id) {
  final key = id.trim().toLowerCase();
  for (final provider in crmProviders) {
    if (provider.id == key) return provider;
  }
  return null;
}
