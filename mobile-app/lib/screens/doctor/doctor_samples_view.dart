import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';

class DoctorSamplesView extends ConsumerStatefulWidget {
  const DoctorSamplesView({super.key});

  @override
  ConsumerState<DoctorSamplesView> createState() => _DoctorSamplesViewState();
}

class _DoctorSamplesViewState extends ConsumerState<DoctorSamplesView> {
  String? _selectedProductId;
  int _quantityPacks = 1;
  int _courseEquiv = 1;
  final TextEditingController _indicationCtrl = TextEditingController();
  bool _submitting = false;
  String? _feedbackMsg;
  bool _feedbackError = false;

  @override
  void dispose() {
    _indicationCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitSampleRequest(String productId) async {
    setState(() {
      _submitting = true;
      _feedbackMsg = null;
      _feedbackError = false;
    });
    try {
      final res = await ref.read(fieldAppProvider.notifier).requestDoctorEvaluationSample(
            productId: productId,
            quantityPacks: _quantityPacks,
            patientCourseEquiv: _courseEquiv,
            clinicalIndication: _indicationCtrl.text.trim(),
          );
      _indicationCtrl.clear();
      if (mounted) {
        setState(() {
          _feedbackError = false;
          _feedbackMsg =
              'Evaluation sample approved. Remaining UCPMP 2024 annual quota: ${res['remaining_packs']} / ${res['annual_cap']} packs.';
        });
      }
    } on DioException catch (e) {
      final detail = e.response?.data is Map ? e.response!.data['detail'] : null;
      String msg = e.message ?? e.toString();
      if (detail is Map && detail['message'] != null) {
        msg = '${detail['regulation'] ?? 'UCPMP 2024 Block'}: ${detail['message']}';
      } else if (detail != null) {
        msg = detail.toString();
      }
      if (mounted) {
        setState(() {
          _feedbackError = true;
          _feedbackMsg = msg;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _feedbackError = true;
          _feedbackMsg = e.toString();
        });
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fieldAppProvider);
    final quotas = ((state.doctorQuotas['quotas'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final requests = ((state.doctorQuotas['requests'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final String? activeProductId = (_selectedProductId != null &&
            quotas.any((q) => q['product_id']?.toString() == _selectedProductId))
        ? _selectedProductId
        : (quotas.isNotEmpty ? quotas.first['product_id']?.toString() : null);

    return RefreshIndicator(
      onRefresh: () => ref.read(fieldAppProvider.notifier).refreshData(),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'UCPMP 2024 Clinical Evaluation Sample Quotas',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Strict statutory cap: max 12 sample packs per year per molecule, max 3 patient-treatment courses per evaluation request.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => ref.read(fieldAppProvider.notifier).refreshData(),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Refresh Quotas'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (quotas.isEmpty)
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: const Color(0xFF0D131E),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF1F2A3C)),
              ),
              child: const Text(
                'No formulary SKUs linked to this clinical workspace yet. Link to a Pharma Org ID or register SKUs to view remaining UCPMP sample quotas.',
                style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
              ),
            )
          else ...[
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: quotas.map((q) {
                final used = (q['ytd_packs_used'] as num?)?.toInt() ?? 0;
                final cap = (q['annual_cap'] as num?)?.toInt() ?? 12;
                final remaining = (q['remaining_packs'] as num?)?.toInt() ?? 0;
                final sedative = q['is_controlled_sedative'] == true;
                final ratio = cap > 0 ? (used / cap).clamp(0.0, 1.0) : 0.0;
                return SizedBox(
                  width: 300,
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0D131E),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: sedative
                            ? const Color(0xFFFB7185)
                            : const Color(0xFF1F2A3C),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${q['name']} (${q['sku_code']})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            Text(
                              '$used / $cap',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: remaining == 0
                                    ? const Color(0xFFFB7185)
                                    : const Color(0xFF2DD4BF),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          sedative
                              ? 'Controlled Schedule H1 / X — Sample Blocked'
                              : '$remaining packs remaining this calendar year',
                          style: TextStyle(
                            fontSize: 11,
                            color: sedative
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFF94A3B8),
                          ),
                        ),
                        const SizedBox(height: 8),
                        LinearProgressIndicator(
                          value: ratio,
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(4),
                          color: sedative || remaining == 0
                              ? const Color(0xFFFB7185)
                              : const Color(0xFF14B8A6),
                          backgroundColor: const Color(0xFF1E293B),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF0D131E),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF14B8A6).withValues(alpha: 0.45)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'REQUEST PATIENT EVALUATION PACK',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF14B8A6),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      SizedBox(
                        width: 280,
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: activeProductId,
                          decoration: const InputDecoration(
                            labelText: 'Select Medicine SKU',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: quotas
                              .map(
                                (q) => DropdownMenuItem(
                                  value: q['product_id']?.toString() ?? '',
                                  child: Text('${q['name']} (${q['sku_code']})'),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setState(() => _selectedProductId = v),
                        ),
                      ),
                      SizedBox(
                        width: 150,
                        child: DropdownButtonFormField<int>(
                          isExpanded: true,
                          initialValue: _quantityPacks,
                          decoration: const InputDecoration(
                            labelText: 'Sample Packs',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [1, 2, 3, 4, 6, 12]
                              .map((n) => DropdownMenuItem(value: n, child: Text('$n pack(s)')))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _quantityPacks = v);
                          },
                        ),
                      ),
                      SizedBox(
                        width: 170,
                        child: DropdownButtonFormField<int>(
                          isExpanded: true,
                          initialValue: _courseEquiv,
                          decoration: const InputDecoration(
                            labelText: 'Patient Courses',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [1, 2, 3, 4]
                              .map((n) => DropdownMenuItem(value: n, child: Text('$n course(s)')))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _courseEquiv = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _indicationCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Clinical Evaluation Indication (Optional)',
                      hintText: 'e.g. Statin-intolerant dyslipidemia outpatient titration',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: (_submitting || activeProductId == null)
                        ? null
                        : () => _submitSampleRequest(activeProductId),
                    icon: const Icon(Icons.medication_liquid, size: 18),
                    label: Text(
                      _submitting
                          ? 'Validating UCPMP 2024 Compliance...'
                          : 'Submit Sample Request',
                    ),
                  ),
                  if (_feedbackMsg != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color:
                            _feedbackError ? const Color(0xFF2B121B) : const Color(0xFF0F2623),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _feedbackError
                              ? const Color(0xFFFB7185)
                              : const Color(0xFF14B8A6),
                        ),
                      ),
                      child: Text(
                        _feedbackMsg!,
                        style: TextStyle(
                          fontSize: 12,
                          color: _feedbackError
                              ? const Color(0xFFFECDD3)
                              : const Color(0xFF99F6E4),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (requests.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              'YOUR EVALUATION PACK LEDGER (${requests.length})',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: Color(0xFF94A3B8),
              ),
            ),
            const SizedBox(height: 8),
            ...requests.map((r) {
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D131E),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF1F2A3C)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.verified, color: Color(0xFF14B8A6), size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${r['quantity_packs']} pack(s) · ${r['patient_course_equiv']} course(s) · ${r['clinical_indication'] ?? 'General clinical evaluation'}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    Text(
                      r['status']?.toString() ?? 'Approved',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF2DD4BF),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}
