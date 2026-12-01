class AvatarService {
  // DiceBear API avatar styles
  static const List<String> avatarStyles = [
    'avataaars',
    'avataaars-neutral',
    'bottts',
    'pixel-art',
  ];

  static const Map<String, String> styleNames = {
    'avataaars': 'Avataaars',
    'avataaars-neutral': 'Neutral',
    'bottts': 'Bottts',
    'pixel-art': 'Pixel Art',
  };

  // Generate avatar URL from DiceBear API
  static String generateAvatarUrl(String seed, {String style = 'avataaars'}) {
    // URL encode the seed to handle special characters and spaces
    final encodedSeed = Uri.encodeComponent(seed);
    // DiceBear API v7 only accepts: seed parameter (no scale or backgroundColor)
    return 'https://api.dicebear.com/7.x/$style/svg?seed=$encodedSeed';
  }

  // Get all available styles with names
  static List<Map<String, String>> getAvailableStyles() {
    return avatarStyles.map((style) {
      return {'id': style, 'name': styleNames[style] ?? style};
    }).toList();
  }
}
