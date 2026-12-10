export const INSURANCE_QUOTE_EMAIL = 'auckmund@gmail.com'
export const INSURANCE_PROFILE_IDS = ['prof_8f38952cf8e54ef9']
export const INSURANCE_SLUGS = ['znjj22']

export const INSURANCE_CATEGORIES = [
  { id: 'personal', label: 'Personal' },
  { id: 'business', label: 'Business' },
  { id: 'specialised', label: 'Specialised' },
  { id: 'agriculture', label: 'Agriculture' },
  { id: 'smart', label: 'smART' }
]

/** Momentum Short-Term Insurance products offered on Get a Quote. */
export const INSURANCE_PRODUCTS = [
  {
    id: 'five_star_plus',
    label: 'Momentum Five Star Plus',
    category: 'personal',
    logo: '/msti/Five-Star-Plus-Primary.png'
  },
  {
    id: 'woman',
    label: 'Woman',
    category: 'personal',
    logo: '/msti/MSTI-Icon-Hand-Bag.png'
  },
  {
    id: 'fifty_five_plus',
    label: '55 Plus',
    category: 'personal',
    logo: '/msti/MSTI-Icon-Elderly.png'
  },
  {
    id: 'professional',
    label: 'Professional',
    category: 'personal',
    logo: '/msti/MSTI-Icon-User.png'
  },
  {
    id: 'petmed',
    label: 'PetMed',
    category: 'personal',
    logo: '/msti/MSTI-Icon-Pet.png'
  },
  {
    id: 'deposit_assist',
    label: 'Deposit Assist',
    category: 'personal',
    logo: '/msti/MSTI-Icon-Deposit-Assist.png'
  },
  {
    id: 'mechanical_breakdown',
    label: 'Mechanical Breakdown',
    category: 'personal',
    logo: '/msti/MSTI-Icon-Car.png'
  },
  {
    id: 'optimum',
    label: 'Momentum Optimum',
    category: 'personal',
    logo: '/msti/Optimum.png'
  },
  {
    id: 'multitrade',
    label: 'Momentum MultiTrade',
    category: 'business',
    logo: '/msti/multi-trade.png'
  },
  {
    id: 'accicare',
    label: 'Momentum AcciCare',
    category: 'specialised',
    logo: '/msti/accicare-white.png',
    logoOnDark: true
  },
  {
    id: 'asset_all_risk',
    label: 'Momentum Asset All Risk',
    category: 'specialised',
    logo: '/msti/assets-all-risk-white.png',
    logoOnDark: true
  },
  {
    id: 'engineering',
    label: 'Momentum Engineering',
    category: 'specialised',
    logo: '/msti/engineering-white.png',
    logoOnDark: true
  },
  {
    id: 'guarantees',
    label: 'Momentum Guarantees',
    category: 'specialised',
    logo: '/msti/guarantees-white.png',
    logoOnDark: true
  },
  {
    id: 'marine',
    label: 'Momentum Marine',
    category: 'specialised',
    logo: '/msti/marine-white.png',
    logoOnDark: true
  },
  {
    id: 'specialist_liabilities',
    label: 'Momentum Specialist Liabilities',
    category: 'specialised',
    logo: '/msti/specialist-liabilities-white.png',
    logoOnDark: true
  },
  {
    id: 'multifarm',
    label: 'Momentum MultiFarm',
    category: 'agriculture',
    logo: '/msti/multi-farm.png'
  },
  {
    id: 'smart',
    label: 'Momentum smART',
    category: 'smart',
    logo: '/msti/MSTI-smART-Slogan-Colour.png'
  }
]

export const INSURANCE_FALLBACK_LOGO = '/msti/MSTI-Logo-Primary.png'

export function insuranceEnabled(profile) {
  const id = String(profile?.remoteProfileId || profile?.id || '').trim()
  const slug = String(profile?.shareSlug || '').trim().toLowerCase()
  if (id && INSURANCE_PROFILE_IDS.includes(id)) return true
  if (slug && INSURANCE_SLUGS.includes(slug)) return true
  return false
}

export function insuranceProductsForCategory(categoryId) {
  const key = String(categoryId || '').trim()
  return INSURANCE_PRODUCTS.filter((p) => p.category === key)
}

export function findInsuranceProduct(productId) {
  const key = String(productId || '').trim()
  return INSURANCE_PRODUCTS.find((p) => p.id === key) || null
}

export function isValidInsuranceProduct(categoryId, productId) {
  const product = findInsuranceProduct(productId)
  return !!(product && product.category === String(categoryId || '').trim())
}
