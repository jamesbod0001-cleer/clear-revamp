class IdentityUtils {
  IdentityUtils._();

  /// Compares a user's profile name against a resolved bank account name.
  /// Uses fuzzy token matching to account for different name orders and extra middle names.
  static bool isNameMatch({
    required String userName,
    required String bankAccountName,
  }) {
    if (userName.trim().isEmpty || bankAccountName.trim().isEmpty) {
      return false;
    }

    // Helper function to normalize and tokenize names
    Set<String> tokenize(String name) {
      return name
          .toLowerCase()
          // Replace hyphens and common separators with spaces
          .replaceAll(RegExp(r'[-_]'), ' ')
          // Remove all other non-alphanumeric characters
          .replaceAll(RegExp(r'[^\w\s]'), '')
          .split(RegExp(r'\s+'))
          // Ignore 1 or 2 letter initials (e.g., "A", "O")
          // because banks often abbreviate middle names which ruins strict matching
          .where((t) => t.length > 2)
          .toSet();
    }

    final userTokens = tokenize(userName);
    final bankTokens = tokenize(bankAccountName);

    // If the user's name didn't result in any valid tokens, fail safely
    if (userTokens.isEmpty || bankTokens.isEmpty) {
      return false;
    }

    // Ensure EVERY significant word in the Cleer user's name
    // exists somewhere in the bank account name.
    return userTokens.every((token) => bankTokens.contains(token));
  }

  static const _unaccented = {
    'A': 'ÀÁÂÃÄÅĀĂĄẠẢ', 'C': 'ÇĆĈĊČ', 'D': 'Ď', 'E': 'ÈÉÊËĒĔĖĘĚẸẺẼ', 'G': 'ĜĞĠĢ', 'H': 'Ĥ',
    'I': 'ÌÍÎÏĨĪĬĮİỊỈ', 'J': 'Ĵ', 'K': 'Ķ', 'L': 'ĹĻĽ', 'N': 'ÑŃŅŇǸ', 'O': 'ÒÓÔÕÖŌŎŐỌỎ', 'R': 'ŔŖŘ',
    'S': 'ŚŜŞŠṢ', 'T': 'ŢŤ', 'U': 'ÙÚÛÜŨŪŬŮŰŲỤỦ', 'W': 'Ŵ', 'Y': 'ÝŸŶỲỴỸ', 'Z': 'ŹŻŽ',
  };

  static List<String> _words(String name) {
    var text = name.toUpperCase().replaceAll(RegExp('[\u0300-\u036f]'), '');
    _unaccented.forEach((plain, accented) => text = text.replaceAll(RegExp('[$accented]'), plain));
    return text.replaceAll(RegExp('[^A-Z ]'), ' ').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  }

  /// The payout rule (amplify/functions/shared/name-match.ts, sameNameBankStyle), kept the same here so the app
  /// never refuses an account the payout would accept: every expected word is in the bank's name as a whole word,
  /// as part of joined words, or once at most as an initial, with two full words matching on both sides.
  static bool _sameNameBankStyle(List<String> expected, List<String> given) {
    List<String> without(List<String> list, List<int> picked) => [
      for (var i = 0; i < list.length; i++)
        if (!picked.contains(i)) list[i],
    ];
    bool go(List<String> xs, List<String> ys, int fullX, int fullY, int initials) {
      if (xs.isEmpty) return fullX >= 2 && fullY >= 2 && initials <= 1;
      final x = xs.first;
      final rest = xs.sublist(1);
      final exact = ys.indexOf(x);
      if (exact >= 0 && go(rest, without(ys, [exact]), fullX + 1, fullY + 1, initials)) return true;
      for (var i = 0; i < ys.length; i++) {
        for (var j = 0; j < ys.length; j++) {
          if (i == j || ys[i].length < 2 || ys[j].length < 2) continue;
          if (ys[i] + ys[j] == x && go(rest, without(ys, [i, j]), fullX + 1, fullY + 2, initials)) return true;
          for (var k = 0; k < ys.length; k++) {
            if (k == i || k == j || ys[k].length < 2) continue;
            if (ys[i] + ys[j] + ys[k] == x && go(rest, without(ys, [i, j, k]), fullX + 1, fullY + 3, initials)) {
              return true;
            }
          }
        }
      }
      if (x.length >= 2) {
        for (var i = 0; i < rest.length; i++) {
          if (rest[i].length < 2) continue;
          for (final joined in [x + rest[i], rest[i] + x]) {
            final y = ys.indexOf(joined);
            if (y >= 0 && go(without(rest, [i]), without(ys, [y]), fullX + 2, fullY + 1, initials)) return true;
          }
          for (var j = 0; j < rest.length; j++) {
            if (j == i || rest[j].length < 2) continue;
            for (final joined in [x + rest[i] + rest[j], rest[i] + x + rest[j], rest[i] + rest[j] + x]) {
              final y = ys.indexOf(joined);
              if (y >= 0 && go(without(rest, [i, j]), without(ys, [y]), fullX + 3, fullY + 1, initials)) return true;
            }
          }
        }
      }
      if (initials == 0) {
        for (var i = 0; i < ys.length; i++) {
          final initial = (x.length == 1) != (ys[i].length == 1) && x[0] == ys[i][0];
          if (initial && go(rest, without(ys, [i]), fullX, fullY, 1)) return true;
        }
      }
      return false;
    }

    return go(expected, given, 0, 0, 0);
  }

  /// True when a bank account name carries this first name and surname, in the bank's own spelling.
  static bool identityNamesMatch({required String account, required String first, required String last}) {
    final f = _words(first), l = _words(last);
    if (f.isEmpty || l.isEmpty) return false;
    return _sameNameBankStyle([...f, ...l], _words(account));
  }

  /// True when a bank account name is this registered business name (LTD and LIMITED are the same word).
  static bool businessNamesMatch(String entered, String registered) {
    String tokens(String name) => _words(name).map((w) => w == 'LTD' ? 'LIMITED' : w).join(' ');
    return tokens(entered).isNotEmpty && tokens(entered) == tokens(registered);
  }
}
