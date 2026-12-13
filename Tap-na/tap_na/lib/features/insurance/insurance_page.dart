import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_constants.dart';
import '../../core/models/profile_data.dart';
import '../home/card_api.dart';
import 'insurance_catalog.dart';

class InsurancePage extends StatefulWidget {
  const InsurancePage({super.key, required this.profile});

  final ProfileData profile;

  @override
  State<InsurancePage> createState() => _InsurancePageState();
}

class _InsurancePageState extends State<InsurancePage> {
  static const _red = Color(momentumRed);

  late String _categoryId;
  late String _productId;
  late final TextEditingController _firstName;
  late final TextEditingController _surname;
  late final TextEditingController _email;
  late final TextEditingController _phone;
  final _idNumber = TextEditingController();
  final _employer = TextEditingController();
  final _occupation = TextEditingController();
  final _message = TextEditingController();
  bool _submitting = false;
  bool _submitted = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _categoryId = insuranceCategories.first.id;
    _productId = insuranceProductsForCategory(_categoryId).first.id;
    final parts = _splitName(widget.profile.name);
    _firstName = TextEditingController(text: parts.$1);
    _surname = TextEditingController(text: parts.$2);
    _email = TextEditingController(text: widget.profile.email);
    _phone = TextEditingController(text: widget.profile.phone);
  }

  @override
  void dispose() {
    _firstName.dispose();
    _surname.dispose();
    _email.dispose();
    _phone.dispose();
    _idNumber.dispose();
    _employer.dispose();
    _occupation.dispose();
    _message.dispose();
    super.dispose();
  }

  InsuranceProduct? get _product => findInsuranceProduct(_productId);

  List<InsuranceProduct> get _categoryProducts =>
      insuranceProductsForCategory(_categoryId);

  bool get _available => insuranceEnabled(widget.profile);

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textMutedColor(context);

    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      appBar: AppBar(
        backgroundColor: AppConstants.backgroundColor(context),
        foregroundColor: text,
        elevation: 0,
        title: const Text('Insurance', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          if (!_available) ...[
            Text('Insurance', style: TextStyle(color: text, fontSize: 24, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
              'Insurance quotes are not available on this card.',
              style: TextStyle(color: muted, fontSize: 14),
            ),
          ] else ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.asset(insuranceHeroAsset, fit: BoxFit.cover, height: 180, width: double.infinity),
            ),
            const SizedBox(height: 20),
            Text('Get a quote', style: TextStyle(color: text, fontSize: 24, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
              'Simply complete the form below to receive a quote for Momentum Short-Term Insurance.',
              style: TextStyle(color: muted, fontSize: 14, height: 1.4),
            ),
            const SizedBox(height: 20),
            _productStrip(context),
            const SizedBox(height: 24),
            _dropdown(
              context,
              label: 'Product category *',
              value: _categoryId,
              items: [
                for (final cat in insuranceCategories)
                  DropdownMenuItem(value: cat.id, child: Text(cat.label)),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() {
                  _categoryId = value;
                  final list = insuranceProductsForCategory(value);
                  if (!list.any((item) => item.id == _productId)) {
                    _productId = list.isEmpty ? '' : list.first.id;
                  }
                });
              },
            ),
            const SizedBox(height: 12),
            _dropdown(
              context,
              label: 'Select a product for your quote *',
              value: _categoryProducts.any((item) => item.id == _productId) ? _productId : null,
              items: [
                for (final item in _categoryProducts)
                  DropdownMenuItem(value: item.id, child: Text(item.label)),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() => _productId = value);
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _field(context, 'First Name *', _firstName)),
                const SizedBox(width: 12),
                Expanded(child: _field(context, 'Surname *', _surname)),
              ],
            ),
            const SizedBox(height: 12),
            _field(context, 'Email address *', _email, keyboard: TextInputType.emailAddress),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _field(context, 'Phone number *', _phone, keyboard: TextInputType.phone)),
                const SizedBox(width: 12),
                Expanded(child: _field(context, 'ID number', _idNumber)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _field(context, 'Employer', _employer)),
                const SizedBox(width: 12),
                Expanded(child: _field(context, 'Occupation', _occupation)),
              ],
            ),
            const SizedBox(height: 12),
            _field(context, 'Write a message *', _message, maxLines: 4),
            if (_submitted)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text(
                  'Thank you. Your quote request has been sent. We will be in touch.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFF34D399), fontSize: 14),
                ),
              )
            else if (_error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  _error,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFFF87171), fontSize: 14),
                ),
              ),
            const SizedBox(height: 16),
            if (!_submitted)
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  disabledBackgroundColor: const Color(0xFFD4D4D8),
                  minimumSize: const Size.fromHeight(48),
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                onPressed: _submitting ? null : _submit,
                child: Text(_submitting ? 'Sending…' : 'Submit'),
              )
            else
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: text,
                  side: BorderSide(color: AppConstants.borderColor(context)),
                  minimumSize: const Size.fromHeight(48),
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                onPressed: _resetForm,
                child: const Text('Send another quote'),
              ),
          ],
          const SizedBox(height: 40),
          Center(
            child: Image.asset(insuranceFallbackLogo, height: 32),
          ),
        ],
      ),
    );
  }

  Widget _productStrip(BuildContext context) {
    final product = _product;
    final onDark = product?.logoOnDark == true;
    return Container(
      constraints: const BoxConstraints(minHeight: 96),
      padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
      decoration: BoxDecoration(
        color: onDark ? _red : Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Image.asset(
                product?.logo ?? insuranceFallbackLogo,
                height: 64,
                fit: BoxFit.contain,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: product == null ? null : () => _openLearnMore(context, product),
            style: TextButton.styleFrom(
              foregroundColor: Colors.black,
              backgroundColor: onDark ? Colors.white : const Color(0x0D000000),
              side: onDark ? null : const BorderSide(color: Color(0x26000000)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: const StadiumBorder(),
              textStyle: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
              ),
            ),
            icon: const Icon(Icons.info_outline, size: 16),
            label: const Text('LEARN MORE'),
          ),
        ],
      ),
    );
  }

  Future<void> _openLearnMore(BuildContext context, InsuranceProduct product) {
    final onDark = product.logoOnDark;
    final card = AppConstants.cardColor(context);
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textMutedColor(context);
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        product.label,
                        style: TextStyle(color: text, fontSize: 18, fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.close, color: text),
                    ),
                  ],
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                  decoration: BoxDecoration(
                    color: onDark ? _red : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Center(
                    child: Image.asset(product.logo, height: 56, fit: BoxFit.contain),
                  ),
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    product.summary,
                    style: TextStyle(color: muted, fontSize: 14, height: 1.45),
                  ),
                ),
                const SizedBox(height: 12),
                for (final line in product.highlights)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.check_circle, size: 16, color: muted),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(line, style: TextStyle(color: text, fontSize: 14)),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  onPressed: () => launchUrl(Uri.parse(product.url), mode: LaunchMode.externalApplication),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('Visit website'),
                      SizedBox(width: 8),
                      Icon(Icons.open_in_new, size: 18),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: text,
                    side: BorderSide(color: AppConstants.borderColor(context)),
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _dropdown(
    BuildContext context, {
    required String label,
    required String? value,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
  }) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textMutedColor(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: TextStyle(
            color: muted,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          key: ValueKey('$label-$value'),
          initialValue: value,
          items: items,
          onChanged: onChanged,
          isExpanded: true,
          dropdownColor: AppConstants.cardColor(context),
          style: TextStyle(color: text, fontSize: 15),
          decoration: _inputDecoration(context),
        ),
      ],
    );
  }

  Widget _field(
    BuildContext context,
    String label,
    TextEditingController controller, {
    TextInputType? keyboard,
    int maxLines = 1,
  }) {
    final muted = AppConstants.textMutedColor(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: TextStyle(
            color: muted,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          keyboardType: keyboard,
          maxLines: maxLines,
          style: TextStyle(color: AppConstants.textColor(context), fontSize: 15),
          decoration: _inputDecoration(context),
        ),
      ],
    );
  }

  InputDecoration _inputDecoration(BuildContext context) {
    final border = AppConstants.borderColor(context);
    return InputDecoration(
      filled: true,
      fillColor: AppConstants.cardColor(context),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppConstants.textColor(context)),
      ),
    );
  }

  void _resetForm() {
    setState(() {
      _submitted = false;
      _error = '';
      _idNumber.clear();
      _employer.clear();
      _occupation.clear();
      _message.clear();
    });
  }

  Future<void> _submit() async {
    final product = _product;
    final firstName = _firstName.text.trim();
    final surname = _surname.text.trim();
    final email = _email.text.trim();
    final phone = _phone.text.trim();
    final message = _message.text.trim();
    if (product == null) {
      setState(() => _error = 'Select a product for your quote.');
      return;
    }
    if (firstName.isEmpty) {
      setState(() => _error = 'First name is required.');
      return;
    }
    if (surname.isEmpty) {
      setState(() => _error = 'Surname is required.');
      return;
    }
    if (email.isEmpty) {
      setState(() => _error = 'Email address is required.');
      return;
    }
    if (phone.isEmpty) {
      setState(() => _error = 'Phone number is required.');
      return;
    }
    if (message.isEmpty) {
      setState(() => _error = 'Please write a message.');
      return;
    }
    final profileId = widget.profile.profileId;
    if (profileId.isEmpty) {
      setState(() => _error = 'This card is not available for quotes right now.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = '';
    });
    try {
      await postCardJson('/api/profiles/$profileId/insurance-quote', {
        'category': _categoryId,
        'productId': product.id,
        'productLabel': product.label,
        'firstName': firstName,
        'surname': surname,
        'email': email,
        'phone': phone,
        'idNumber': _idNumber.text.trim(),
        'employer': _employer.text.trim(),
        'occupation': _occupation.text.trim(),
        'message': message,
      });
      if (!mounted) return;
      setState(() {
        _submitted = true;
        _submitting = false;
      });
    } on CardRequestException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _submitting = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not send your quote request.';
        _submitting = false;
      });
    }
  }

  (String, String) _splitName(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty) return ('', '');
    if (parts.length == 1) return (parts.first, '');
    return (parts.first, parts.sublist(1).join(' '));
  }
}
