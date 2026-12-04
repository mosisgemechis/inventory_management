import 'package:flutter/material.dart';

import '../utils/user_messages.dart';
import '../constants/colors.dart';
import '../services/import_service.dart';

class BulkImportLandingDialog extends StatefulWidget {
  final VoidCallback onSelectFile;

  const BulkImportLandingDialog({
    super.key,
    required this.onSelectFile,
  });

  @override
  State<BulkImportLandingDialog> createState() => _BulkImportLandingDialogState();
}

class _BulkImportLandingDialogState extends State<BulkImportLandingDialog> {
  final ImportService _importService = ImportService();
  bool _isDownloadingTemplate = false;

  Future<void> _handleDownloadTemplate() async {
    setState(() => _isDownloadingTemplate = true);
    try {
      final savedPath = await _importService.downloadTemplateFile();
      if (!mounted) return;
      if (savedPath != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Template saved successfully to: $savedPath"),
            backgroundColor: AppColors.success,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(describeError(e,
              action: 'Try saving the template again.').oneLine),
          backgroundColor: AppColors.danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _isDownloadingTemplate = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.grey.shade50;
    final borderColor = isDark ? Colors.white12 : Colors.grey.shade300;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        // A fixed 850 px width overflowed every phone; cap it and let the
        // dialog shrink to the screen instead.
        constraints: const BoxConstraints(maxWidth: 850, maxHeight: 700),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.secondary.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.file_upload_outlined,
                        color: AppColors.secondary, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "Bulk Product Import",
                          style: TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          "Upload .xlsx or .csv spreadsheet to import products in bulk.",
                          style: TextStyle(
                              fontSize: 13, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                    tooltip: "Close",
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 16),

              // Scrollable Content
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Required vs Optional Fields Panel
                      LayoutBuilder(builder: (context, constraints) {
                        final requiredPanel = _fieldPanel(
                          title: "Required Fields",
                          icon: Icons.check_circle_rounded,
                          iconColor: AppColors.success,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          badges: const [
                            _FieldSpec("Product Name", "Name, Item"),
                            _FieldSpec("Selling Price", "Price, SP"),
                            _FieldSpec("Buying Price", "Cost, BP"),
                            _FieldSpec("Quantity", "Qty, Stock"),
                            _FieldSpec("Low Stock Alert", "Threshold, Min"),
                          ],
                        );
                        final optionalPanel = _fieldPanel(
                          title: "Optional Fields",
                          icon: Icons.add_circle_outline_rounded,
                          iconColor: AppColors.textSecondary,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          badges: const [
                            _FieldSpec("Barcode / SKU",
                                "Auto-generated if blank",
                                isOptional: true),
                            _FieldSpec("Expiry Date", "YYYY-MM-DD",
                                isOptional: true),
                            _FieldSpec("Branch", "Current branch",
                                isOptional: true),
                            _FieldSpec("Supplier", "Optional vendor",
                                isOptional: true),
                          ],
                        );

                        // Two side-by-side panels need ~560 px; below that the
                        // card headers ("Required Fields") used to overflow.
                        if (constraints.maxWidth < 560) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              requiredPanel,
                              const SizedBox(height: 12),
                              optionalPanel,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: requiredPanel),
                            const SizedBox(width: 12),
                            Expanded(child: optionalPanel),
                          ],
                        );
                      }),
                      const SizedBox(height: 16),

                      // Sample Template Preview
                      const Text(
                        "Sample Data Preview",
                        style:
                            TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          headingRowHeight: 32,
                          dataRowMinHeight: 28,
                          dataRowMaxHeight: 36,
                          columnSpacing: 16,
                          columns: const [
                            DataColumn(
                                label: Text("Product Name *",
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold))),
                            DataColumn(
                                label: Text("Selling Price *",
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold))),
                            DataColumn(
                                label: Text("Buying Price *",
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold))),
                            DataColumn(
                                label: Text("Quantity *",
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold))),
                            DataColumn(
                                label: Text("Low Stock Qty *",
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold))),
                            DataColumn(
                                label: Text("Barcode",
                                    style: TextStyle(fontSize: 11))),
                            DataColumn(
                                label: Text("Expiry Date",
                                    style: TextStyle(fontSize: 11))),
                          ],
                          rows: const [
                            DataRow(cells: [
                              DataCell(Text("Paracetamol 500mg",
                                  style: TextStyle(fontSize: 11))),
                              DataCell(Text("15.00",
                                  style: TextStyle(fontSize: 11))),
                              DataCell(Text("10.00",
                                  style: TextStyle(fontSize: 11))),
                              DataCell(
                                  Text("100", style: TextStyle(fontSize: 11))),
                              DataCell(
                                  Text("10", style: TextStyle(fontSize: 11))),
                              DataCell(Text("690123456789",
                                  style: TextStyle(fontSize: 11))),
                              DataCell(Text("2026-12-31",
                                  style: TextStyle(fontSize: 11))),
                            ]),
                            DataRow(cells: [
                              DataCell(Text("Coca Cola 500ml",
                                  style: TextStyle(fontSize: 11))),
                              DataCell(Text("35.00",
                                  style: TextStyle(fontSize: 11))),
                              DataCell(Text("25.00",
                                  style: TextStyle(fontSize: 11))),
                              DataCell(
                                  Text("50", style: TextStyle(fontSize: 11))),
                              DataCell(
                                  Text("5", style: TextStyle(fontSize: 11))),
                              DataCell(Text("5449000000996",
                                  style: TextStyle(fontSize: 11))),
                              DataCell(
                                  Text("-", style: TextStyle(fontSize: 11))),
                            ]),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 16),

              // Footer Actions — stacked on a phone so the download label does
              // not paint a "RIGHT OVERFLOWED" stripe.
              LayoutBuilder(builder: (context, constraints) {
                final downloadButton = OutlinedButton.icon(
                  onPressed:
                      _isDownloadingTemplate ? null : _handleDownloadTemplate,
                  icon: _isDownloadingTemplate
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.download_rounded, size: 16),
                  label: const Text("Download Sample Template (.xlsx)",
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                );
                final cancelButton = TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text("Cancel"),
                );
                final selectButton = ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.onSelectFile();
                  },
                  icon: const Icon(Icons.folder_open_rounded, size: 18),
                  label: const Text("Select Excel File",
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.secondary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 14),
                  ),
                );

                if (constraints.maxWidth < 560) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      downloadButton,
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: cancelButton),
                          const SizedBox(width: 8),
                          Expanded(child: selectButton),
                        ],
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    downloadButton,
                    const Spacer(),
                    cancelButton,
                    const SizedBox(width: 8),
                    selectButton,
                  ],
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fieldPanel({
    required String title,
    required IconData icon,
    required Color iconColor,
    required Color cardBg,
    required Color borderColor,
    required List<_FieldSpec> badges,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: iconColor, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final badge in badges)
            _fieldBadge(badge.label, badge.aliases,
                isOptional: badge.isOptional),
        ],
      ),
    );
  }

  Widget _fieldBadge(String label, String aliases, {bool isOptional = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "• ",
            style: TextStyle(
                fontWeight: FontWeight.bold,
                color:
                    isOptional ? AppColors.textSecondary : AppColors.secondary),
          ),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).textTheme.bodyMedium?.color),
                children: [
                  TextSpan(
                      text: label,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (!isOptional)
                    const TextSpan(
                        text: " *",
                        style: TextStyle(
                            color: AppColors.danger,
                            fontWeight: FontWeight.bold)),
                  TextSpan(
                      text: " ($aliases)",
                      style: const TextStyle(
                          fontSize: 10, color: AppColors.textSecondary)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FieldSpec {
  const _FieldSpec(this.label, this.aliases, {this.isOptional = false});

  final String label;
  final String aliases;
  final bool isOptional;
}
