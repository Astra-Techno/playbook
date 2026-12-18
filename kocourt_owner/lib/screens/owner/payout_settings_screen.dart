import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'owner_copy.dart';

class PayoutSettingsScreen extends StatefulWidget {
  const PayoutSettingsScreen({super.key});

  @override
  State<PayoutSettingsScreen> createState() => _PayoutSettingsScreenState();
}

class _PayoutSettingsScreenState extends State<PayoutSettingsScreen> {
  bool _loading = true;
  bool _saving = false;
  String _accountType = 'bank_account'; // 'bank_account' or 'upi'
  double _commission = 10;
  String? _cfStatus;
  String? _savedAccount; // masked, e.g. ********1234
  String? _savedPan;

  final _holderCtrl  = TextEditingController();
  final _accountCtrl = TextEditingController();
  final _ifscCtrl    = TextEditingController();
  final _upiCtrl     = TextEditingController();
  final _panCtrl     = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _holderCtrl.dispose();
    _accountCtrl.dispose();
    _ifscCtrl.dispose();
    _upiCtrl.dispose();
    _panCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/vendor/profile');
      final profile = res.data['profile'];
      _commission = (res.data['commission'] ?? 10).toDouble();

      if (profile != null) {
        _accountType = profile['account_type'] ?? 'bank_account';
        _holderCtrl.text = profile['account_holder'] ?? '';
        _ifscCtrl.text = profile['ifsc_code'] ?? '';
        _upiCtrl.text = profile['upi_vpa'] ?? '';
        // The API only returns these masked; a blank field keeps the saved value.
        _savedAccount = profile['account_number_masked'];
        _savedPan = profile['pan_masked'];
        _cfStatus = profile['cf_vendor_status'];
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    // Validate
    if (_accountType == 'bank_account') {
      if (_holderCtrl.text.trim().isEmpty || (_accountCtrl.text.trim().isEmpty && _savedAccount == null) || _ifscCtrl.text.trim().isEmpty) {
        _showError(ot('Please fill account holder, account number, and IFSC code'));
        return;
      }
    } else {
      if (_upiCtrl.text.trim().isEmpty) {
        _showError(ot('Enter your UPI ID'));
        return;
      }
    }

    setState(() => _saving = true);
    try {
      final res = await Api().post('/vendor/profile', data: {
        'account_type': _accountType,
        'account_holder': _holderCtrl.text.trim(),
        'account_number': _accountCtrl.text.trim(),
        'ifsc_code': _ifscCtrl.text.trim(),
        'upi_vpa': _upiCtrl.text.trim(),
        'pan_number': _panCtrl.text.trim(),
      });

      final status = res.data['cf_status'] ?? 'pending';
      if (mounted) {
        setState(() => _cfStatus = status);
        if (status == 'active') {
          context.toastSuccess(ot('Payout account verified!'));
        } else if (status == 'error') {
          context.toastError('Saved, but the bank could not verify it: ${res.data['cf_error'] ?? 'check the details'}');
        } else {
          context.toastWarning(ot('Details saved. Verification pending.'));
        }
      }
      _accountCtrl.clear();
      _panCtrl.clear();
      _load();
    } catch (e) {
      _showError(Api.failureMessage(e, fallback: ot('Failed to save. Please try again.')));
    }
    if (mounted) setState(() => _saving = false);
  }

  void _showError(String msg) {
    context.toastError(msg);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(ot('Payout settings'), style: TextStyle(fontWeight: FontWeight.w800)),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
      ),
      body: _loading
          ? const AppLoader()
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Status badge
                  if (_cfStatus != null)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      margin: const EdgeInsets.only(bottom: 20),
                      decoration: BoxDecoration(
                        color: _cfStatus == 'active'
                            ? AppColors.secondary.withValues(alpha: 0.08)
                            : AppColors.warningLight,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _cfStatus == 'active' ? AppColors.secondary.withValues(alpha: 0.3) : AppColors.warningLight,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _cfStatus == 'active' ? Icons.check_circle_rounded : Icons.schedule_rounded,
                            color: _cfStatus == 'active' ? AppColors.secondary : AppColors.warningDark,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _cfStatus == 'active'
                                  ? 'Payout account verified. You\'ll receive ${(100 - _commission).toStringAsFixed(0)}% of each booking.'
                                  : ot('Verification pending. Payouts will start once verified.'),
                              style: TextStyle(
                                fontSize: 13,
                                color: _cfStatus == 'active' ? AppColors.secondary : AppColors.warningDark,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Commission info
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    margin: const EdgeInsets.only(bottom: 24),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline_rounded, color: AppColors.textSecondary, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            otf('Platform fee: {0}% · You receive: {1}% per booking', [_commission.toStringAsFixed(0), (100 - _commission).toStringAsFixed(0)]),
                            style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Account type toggle
                  Text(ot('Payout method'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _accountType = 'bank_account'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            decoration: BoxDecoration(
                              color: _accountType == 'bank_account' ? AppColors.primary.withValues(alpha: 0.1) : AppColors.surfaceDim,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _accountType == 'bank_account' ? AppColors.primary : AppColors.border,
                                width: _accountType == 'bank_account' ? 2 : 1,
                              ),
                            ),
                            child: Column(
                              children: [
                                Icon(Icons.account_balance_rounded,
                                    color: _accountType == 'bank_account' ? AppColors.primary : AppColors.textMuted, size: 28),
                                const SizedBox(height: 6),
                                Text(ot('Bank account'),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                      color: _accountType == 'bank_account' ? AppColors.primary : AppColors.textSecondary,
                                    )),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _accountType = 'upi'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            decoration: BoxDecoration(
                              color: _accountType == 'upi' ? AppColors.primary.withValues(alpha: 0.1) : AppColors.surfaceDim,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _accountType == 'upi' ? AppColors.primary : AppColors.border,
                                width: _accountType == 'upi' ? 2 : 1,
                              ),
                            ),
                            child: Column(
                              children: [
                                Icon(Icons.currency_rupee_rounded,
                                    color: _accountType == 'upi' ? AppColors.primary : AppColors.textMuted, size: 28),
                                const SizedBox(height: 6),
                                Text(ot('UPI'),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                      color: _accountType == 'upi' ? AppColors.primary : AppColors.textSecondary,
                                    )),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),

                  // Account holder name (always shown)
                  _buildField(ot('Account holder name'), _holderCtrl, ot('Full name as per bank/UPI')),

                  // Bank fields
                  if (_accountType == 'bank_account') ...[
                    _buildField(ot('Account number'), _accountCtrl, _savedAccount == null ? '9 to 18 digits' : 'Saved $_savedAccount. Leave blank to keep it', keyboard: TextInputType.number, digits: 18),
                    _buildField(ot('IFSC code'), _ifscCtrl, 'e.g. SBIN0001234'),
                  ],

                  // UPI field
                  if (_accountType == 'upi')
                    _buildField(ot('UPI ID'), _upiCtrl, 'e.g. yourname@upi'),

                  // PAN (optional)
                  _buildField(ot('PAN number (optional)'), _panCtrl, _savedPan == null ? ot('For tax purposes, like ABCDE1234F') : 'Saved $_savedPan. Leave blank to keep it'),

                  const SizedBox(height: 32),

                  // Save button
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const AppSpinner(size: 22, color: Colors.white)
                          : Text(ot('Save and verify'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildField(String label, TextEditingController ctrl, String hint, {TextInputType? keyboard, int? digits}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: AppTextField(
        controller: ctrl,
        label: label,
        hint: hint,
        keyboardType: keyboard,
        inputFormatters: digits == null ? null : [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(digits)],
      ),
    );
  }
}
