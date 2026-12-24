class CrmProvider {
  const CrmProvider({
    required this.id,
    required this.label,
    required this.url,
  });

  final String id;
  final String label;
  final String url;
}

const crmProviders = <CrmProvider>[
  CrmProvider(id: 'sage', label: 'Sage', url: 'https://www.sage.com'),
  CrmProvider(
    id: 'salesforce',
    label: 'Salesforce',
    url: 'https://login.salesforce.com',
  ),
  CrmProvider(id: 'zoho', label: 'Zoho', url: 'https://crm.zoho.com'),
  CrmProvider(id: 'odoo', label: 'Odoo', url: 'https://www.odoo.com/app/crm'),
  CrmProvider(
    id: 'hubspot',
    label: 'HubSpot',
    url: 'https://app.hubspot.com/contacts',
  ),
];

CrmProvider? crmProviderById(String id) {
  final key = id.trim().toLowerCase();
  for (final provider in crmProviders) {
    if (provider.id == key) return provider;
  }
  return null;
}
