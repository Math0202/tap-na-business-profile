import '../../core/models/profile_data.dart';

const insuranceProfileIds = ['prof_8f38952cf8e54ef9'];
const insuranceSlugs = ['znjj22'];
const insuranceFallbackLogo = 'public/msti/MSTI-Logo-Primary.png';
const insuranceHeroAsset = 'public/msti/msi.png';
const insuranceWhiteLogoAsset = 'public/msti/MSTI-Logo-White.png';
const mstiSite = 'https://momentumshortterminsurance.com.na';
const momentumRed = 0xFFC8102E;

class InsuranceCategory {
  const InsuranceCategory({required this.id, required this.label});

  final String id;
  final String label;
}

class InsuranceProduct {
  const InsuranceProduct({
    required this.id,
    required this.label,
    required this.category,
    required this.logo,
    required this.url,
    required this.summary,
    required this.highlights,
    this.logoOnDark = false,
  });

  final String id;
  final String label;
  final String category;
  final String logo;
  final String url;
  final String summary;
  final List<String> highlights;
  final bool logoOnDark;
}

const insuranceCategories = [
  InsuranceCategory(id: 'personal', label: 'Personal'),
  InsuranceCategory(id: 'business', label: 'Business'),
  InsuranceCategory(id: 'specialised', label: 'Specialised'),
  InsuranceCategory(id: 'agriculture', label: 'Agriculture'),
  InsuranceCategory(id: 'smart', label: 'smART'),
];

const insuranceProducts = [
  InsuranceProduct(
    id: 'five_star_plus',
    label: 'Momentum Five Star Plus',
    category: 'personal',
    logo: 'public/msti/Five-Star-Plus-Primary.png',
    url: '$mstiSite/five-star-plus/',
    summary:
        'Flagship personal cover for clients who want reliability, flexibility, and protection against the expected and unexpected.',
    highlights: [
      'All-in-one protection including riots and strikes, and business contents at home',
      'Vehicle, home contents, buildings, and worldwide personal possessions',
      'Built-in lifestyle benefits: free handyman, sickness cover, and legal cover',
      'Optional Five Star 55 Plus, Five Star Women, PetMed, and Mechanical Breakdown',
    ],
  ),
  InsuranceProduct(
    id: 'woman',
    label: 'Woman',
    category: 'personal',
    logo: 'public/msti/MSTI-Icon-Hand-Bag.png',
    url: '$mstiSite/five-star-plus-variations/#women',
    summary:
        'All the comprehensive benefits of Momentum Five Star Plus, tailored for women — including specialised protection such as handbag cover.',
    highlights: [
      'Full Five Star Plus personal cover',
      'Specialised protection for women',
      'Low-cost dedicated handbag and contents cover',
      'Unique discounts and lifestyle benefits',
    ],
  ),
  InsuranceProduct(
    id: 'fifty_five_plus',
    label: '55 Plus',
    category: 'personal',
    logo: 'public/msti/MSTI-Icon-Elderly.png',
    url: '$mstiSite/five-star-plus-variations/#55plus',
    summary:
        'Five Star Plus cover with extra benefits for the next chapter, including zero excesses and cashback.',
    highlights: [
      'All existing Five Star Plus benefits',
      'Exclusive extras tailored for clients 55 and over',
      'Zero excesses and cashback options',
      'Flexible personal risk protection',
    ],
  ),
  InsuranceProduct(
    id: 'professional',
    label: 'Professional',
    category: 'personal',
    logo: 'public/msti/MSTI-Icon-User.png',
    url: '$mstiSite/five-star-plus-variations/#professional',
    summary:
        'The ultimate personal risk solution — Five Star Plus exclusively tailored for professionals.',
    highlights: [
      'Comprehensive Five Star Plus foundation',
      'Cover structured around professional lifestyles',
      'Vehicle, home, and global personal possessions',
      'Access to Five Star Plus lifestyle add-ons',
    ],
  ),
  InsuranceProduct(
    id: 'petmed',
    label: 'PetMed',
    category: 'personal',
    logo: 'public/msti/MSTI-Icon-Pet.png',
    url: '$mstiSite/five-star-plus-add-on/#petmed',
    summary: 'Wellness cover for your pet: medical treatment, illness, or accidental injury.',
    highlights: [
      'Veterinary care for illness and accidental injury',
      'Paid extension on Five Star Plus',
      'Helps manage unexpected pet medical costs',
    ],
  ),
  InsuranceProduct(
    id: 'deposit_assist',
    label: 'Deposit Assist',
    category: 'personal',
    logo: 'public/msti/MSTI-Icon-Deposit-Assist.png',
    url: '$mstiSite/five-star-plus-add-on/#deposit-assist',
    summary: 'Give your limits an extra boost so you can secure your next vehicle deposit.',
    highlights: [
      'Helps fund the deposit on your next vehicle',
      'Paid extension on Five Star Plus',
      'Boosts cover limits when you need extra capacity',
    ],
  ),
  InsuranceProduct(
    id: 'mechanical_breakdown',
    label: 'Mechanical Breakdown',
    category: 'personal',
    logo: 'public/msti/MSTI-Icon-Car.png',
    url: '$mstiSite/five-star-plus-add-on/#mechanical-breakdown',
    summary: 'Advanced mechanical failure protection after the factory warranty has expired.',
    highlights: [
      'Extended cover for vehicle mechanical failures',
      'Paid Five Star Plus lifestyle add-on',
      'Peace of mind once the manufacturer warranty ends',
    ],
  ),
  InsuranceProduct(
    id: 'optimum',
    label: 'Momentum Optimum',
    category: 'personal',
    logo: 'public/msti/Optimum.png',
    url: '$mstiSite/momentum-optimum/',
    summary:
        'Comprehensive mechanical breakdown cover for vehicles as they age — peace of mind motoring after the factory warranty.',
    highlights: [
      'Parts and labour for mechanical failure',
      'Unlimited mileage cover',
      'Tow-in, car hire, and emergency hotel accommodation',
      'Cost saving as your vehicle ages',
    ],
  ),
  InsuranceProduct(
    id: 'multitrade',
    label: 'Momentum MultiTrade',
    category: 'business',
    logo: 'public/msti/multi-trade.png',
    url: '$mstiSite/business/#multitrade',
    summary:
        'Flexible commercial cover for businesses of every size, from small ventures to complex enterprises.',
    highlights: [
      'Property, business interruption, and continuity',
      'Theft, money, and fidelity guarantee',
      'Goods in transit, electronic equipment, and machinery breakdown',
      'Motor fleets, motor traders, public and product liability',
    ],
  ),
  InsuranceProduct(
    id: 'accicare',
    label: 'Momentum AcciCare',
    category: 'specialised',
    logo: 'public/msti/accicare-white.png',
    logoOnDark: true,
    url: '$mstiSite/accicare/',
    summary: 'Robust worldwide personal accident protection designed for executives and their families.',
    highlights: [
      'Personal accident cover (AcciCare)',
      'Worldwide protection',
      'Support during recovery and crisis',
      'Built for leadership teams and families',
    ],
  ),
  InsuranceProduct(
    id: 'asset_all_risk',
    label: 'Momentum Asset All Risk',
    category: 'specialised',
    logo: 'public/msti/assets-all-risk-white.png',
    logoOnDark: true,
    url: '$mstiSite/specialised/',
    summary:
        'Tailored commercial cover for intricate business assets and operational risks (AAR / MultiTrade).',
    highlights: [
      'Asset all risk for complex business assets',
      'Operational risk protection',
      'Fits specialised commercial programmes',
    ],
  ),
  InsuranceProduct(
    id: 'engineering',
    label: 'Momentum Engineering',
    category: 'specialised',
    logo: 'public/msti/engineering-white.png',
    logoOnDark: true,
    url: '$mstiSite/specialised/',
    summary: 'Engineering and construction cover for physical works and operational machinery.',
    highlights: [
      'Construction and engineering works',
      'Machinery and plant protection',
      'Support for complex project risk',
    ],
  ),
  InsuranceProduct(
    id: 'guarantees',
    label: 'Momentum Guarantees',
    category: 'specialised',
    logo: 'public/msti/guarantees-white.png',
    logoOnDark: true,
    url: '$mstiSite/specialised/',
    summary: 'Guarantees and bonds that provide financial security for contractual and legal obligations.',
    highlights: [
      'Contractual and legal guarantees',
      'Bonds for commercial certainty',
      'Specialised underwriting expertise',
    ],
  ),
  InsuranceProduct(
    id: 'marine',
    label: 'Momentum Marine',
    category: 'specialised',
    logo: 'public/msti/marine-white.png',
    logoOnDark: true,
    url: '$mstiSite/marine/',
    summary: 'Cargo, hull, and marine liability cover with specialised marine expertise.',
    highlights: [
      'Cargo and hull protection',
      'Marine liabilities',
      'Supply-chain and shipping risk',
    ],
  ),
  InsuranceProduct(
    id: 'specialist_liabilities',
    label: 'Momentum Specialist Liabilities',
    category: 'specialised',
    logo: 'public/msti/specialist-liabilities-white.png',
    logoOnDark: true,
    url: '$mstiSite/specialist-liabilities/',
    summary: 'Safeguards your professional reputation and leadership team against financial losses.',
    highlights: [
      'Professional and specialist liability',
      'Protection for leadership teams',
      'Tailored beyond standard market policies',
    ],
  ),
  InsuranceProduct(
    id: 'multifarm',
    label: 'Momentum MultiFarm',
    category: 'agriculture',
    logo: 'public/msti/multi-farm.png',
    url: '$mstiSite/agriculture/#multifarm',
    summary:
        'Flexible agricultural cover built for Namibian farming — select the covers that secure your operation.',
    highlights: [
      'Fire cover extendable to fences, livestock, and fodder',
      'Irrigation systems and specialised equipment',
      'Spread of fire, droving, hunting, and game viewing liability',
      'Machinery breakdown, loss of profit, and farm labourer accident cover',
    ],
  ),
  InsuranceProduct(
    id: 'smart',
    label: 'Momentum smART',
    category: 'smart',
    logo: 'public/msti/MSTI-smART-Slogan-Colour.png',
    url: '$mstiSite/smart/',
    summary:
        'Alternative risk transfer: cell captives and contingency policies for control, capacity, and underwriting profit share.',
    highlights: [
      'Cell captive structures with equity participation',
      'Contingency policies that share in underwriting profits',
      'Access to insurance and reinsurance markets',
      'smART Plus and flexible risk-financing options',
    ],
  ),
];

bool insuranceEnabled(ProfileData profile) {
  final id = profile.profileId.trim();
  final slug = profile.shareSlug.trim().toLowerCase();
  if (id.isNotEmpty && insuranceProfileIds.contains(id)) return true;
  if (slug.isNotEmpty && insuranceSlugs.contains(slug)) return true;
  return false;
}

List<InsuranceProduct> insuranceProductsForCategory(String categoryId) {
  return insuranceProducts.where((item) => item.category == categoryId).toList();
}

InsuranceProduct? findInsuranceProduct(String productId) {
  for (final item in insuranceProducts) {
    if (item.id == productId) return item;
  }
  return null;
}
