import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/theme/app_theme.dart';
import '../../data/services/avatar_service.dart';

class AvatarSelector extends StatefulWidget {
  final String userName;
  final String initialStyle;
  final Function(String) onStyleSelected;

  const AvatarSelector({
    Key? key,
    required this.userName,
    required this.initialStyle,
    required this.onStyleSelected,
  }) : super(key: key);

  @override
  State<AvatarSelector> createState() => _AvatarSelectorState();
}

class _AvatarSelectorState extends State<AvatarSelector> {
  late String selectedStyle;

  @override
  void initState() {
    super.initState();
    selectedStyle = widget.initialStyle;
  }

  @override
  Widget build(BuildContext context) {
    final availableStyles = AvatarService.getAvailableStyles();

    return Dialog(
      backgroundColor: AppTheme.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Choose Avatar Style',
              style: GoogleFonts.poppins(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: AppTheme.darkText,
              ),
            ),
            const SizedBox(height: 24),
            // Preview of selected style
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.primaryGreen, width: 3),
              ),
              child: ClipOval(
                child: SvgPicture.network(
                  AvatarService.generateAvatarUrl(
                    widget.userName,
                    style: selectedStyle,
                  ),
                  placeholderBuilder: (context) {
                    return Container(
                      color: AppTheme.primaryGreen.withOpacity(0.2),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Selected: ${AvatarService.styleNames[selectedStyle] ?? selectedStyle}',
              style: GoogleFonts.poppins(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppTheme.lightText,
              ),
            ),
            const SizedBox(height: 24),
            // Grid of avatar styles
            SizedBox(
              height: 200,
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 1,
                ),
                itemCount: availableStyles.length,
                itemBuilder: (context, index) {
                  final style = availableStyles[index];
                  final styleId = style['id']!;
                  final isSelected = selectedStyle == styleId;

                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        selectedStyle = styleId;
                      });
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelected
                              ? AppTheme.primaryGreen
                              : AppTheme.mediumGray,
                          width: isSelected ? 3 : 2,
                        ),
                      ),
                      child: ClipOval(
                        child: SvgPicture.network(
                          AvatarService.generateAvatarUrl(
                            widget.userName,
                            style: styleId,
                          ),
                          placeholderBuilder: (context) {
                            return Container(
                              color: AppTheme.primaryGreen.withOpacity(0.2),
                            );
                          },
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 24),
            // Action buttons
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.lightGray,
                      foregroundColor: AppTheme.darkText,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      'Cancel',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      widget.onStyleSelected(selectedStyle);
                      Navigator.pop(context);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryGreen,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      'Save',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
