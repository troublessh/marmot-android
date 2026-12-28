// Yamabiko Android client — the flag of a node, from what its name says.
//
// Nodes are named by hand ("NL-Amsterdam", "香港-01", "V6VPS-HK-V4",
// "Oracle-A1"); there is no country field to read, so the name itself
// is the source. Detection mirrors _countryOf in
// pages/app_node_section.dart — same place words, same code tokens,
// same Oracle-A1 rule, in the same order — so the flag here and the
// country grouping there never disagree. Keep the two tables in step.

/// Country codes that read as a country as a bare token in a node name.
const Set<String> _alpha2 = {
  'ae', 'ar', 'at', 'au', 'bd', 'be', 'bg', 'br', 'ca', 'ch', 'cl', 'cn',
  'co', 'cz', 'de', 'dk', 'ee', 'eg', 'es', 'fi', 'fr', 'gb', 'gr', 'hk',
  'hr', 'hu', 'id', 'ie', 'il', 'in', 'is', 'it', 'jp', 'ke', 'kh', 'kr',
  'kw', 'kz', 'la', 'lk', 'lt', 'lv', 'mm', 'mn', 'mo', 'mx', 'my', 'ng',
  'nl', 'no', 'np', 'nz', 'pe', 'ph', 'pk', 'pl', 'pt', 'qa', 'ro', 'rs',
  'ru', 'sa', 'se', 'sg', 'si', 'sk', 'th', 'tr', 'tw', 'ua', 'us', 'vn',
  'za',
};

/// Place / country words people put in a node name → the country's
/// code. Chinese words match as substrings; English words need letter
/// boundaries on both sides (the "us" in Russia never fires).
const Map<String, String> _places = {
  '香港': 'hk', 'hong kong': 'hk', 'hongkong': 'hk', '美国': 'us', 'usa': 'us',
  'united states': 'us', 'lax': 'us', 'sfo': 'us', 'los angeles': 'us',
  'san francisco': 'us', '洛杉矶': 'us', '圣何塞': 'us', '硅谷': 'us', '纽约': 'us',
  '西雅图': 'us', '芝加哥': 'us', '达拉斯': 'us', '日本': 'jp', 'osaka': 'jp',
  'tokyo': 'jp', 'japan': 'jp', '东京': 'jp', '大阪': 'jp', '英国': 'gb',
  'uk': 'gb', 'london': 'gb', 'united kingdom': 'gb', 'britain': 'gb',
  'england': 'gb', '伦敦': 'gb', '德国': 'de', 'germany': 'de',
  'frankfurt': 'de', 'berlin': 'de', '法兰克福': 'de', '柏林': 'de', '韩国': 'kr',
  'seoul': 'kr', 'korea': 'kr', '首尔': 'kr', '新加坡': 'sg', 'singapore': 'sg',
  '狮城': 'sg', '印度': 'in', 'india': 'in', 'mumbai': 'in', '孟买': 'in',
  '法国': 'fr', 'france': 'fr', 'paris': 'fr', '巴黎': 'fr', '荷兰': 'nl',
  'netherlands': 'nl', 'amsterdam': 'nl', 'holland': 'nl', '阿姆斯特丹': 'nl',
  '意大利': 'it', 'italy': 'it', 'milan': 'it', '米兰': 'it', '台湾': 'tw',
  'taiwan': 'tw', 'taipei': 'tw', '台北': 'tw', '加拿大': 'ca', 'canada': 'ca',
  'toronto': 'ca', 'vancouver': 'ca', '多伦多': 'ca', '温哥华': 'ca',
  '澳大利亚': 'au', 'australia': 'au', 'sydney': 'au', '澳洲': 'au', '悉尼': 'au',
  '瑞士': 'ch', 'switzerland': 'ch', 'zurich': 'ch', '苏黎世': 'ch', '瑞典': 'se',
  'sweden': 'se', 'stockholm': 'se', '斯德哥尔摩': 'se', '芬兰': 'fi',
  'finland': 'fi', 'helsinki': 'fi', '赫尔辛基': 'fi', '西班牙': 'es',
  'spain': 'es', 'madrid': 'es', '马德里': 'es', '波兰': 'pl', 'poland': 'pl',
  'warsaw': 'pl', '华沙': 'pl', '土耳其': 'tr', 'turkey': 'tr', 'turkiye': 'tr',
  'türkiye': 'tr', 'istanbul': 'tr', '伊斯坦布尔': 'tr', '阿联酋': 'ae',
  'uae': 'ae', 'dubai': 'ae', '迪拜': 'ae', '泰国': 'th', 'thailand': 'th',
  'bangkok': 'th', '曼谷': 'th', '越南': 'vn', 'vietnam': 'vn',
  'viet nam': 'vn', '胡志明': 'vn', '河内': 'vn', '马来西亚': 'my',
  'malaysia': 'my', '吉隆坡': 'my', '印度尼西亚': 'id', 'indonesia': 'id',
  '印尼': 'id', '雅加达': 'id', '菲律宾': 'ph', 'philippines': 'ph',
  'manila': 'ph', '马尼拉': 'ph', '巴西': 'br', 'brazil': 'br', '圣保罗': 'br',
  '墨西哥': 'mx', 'mexico': 'mx', '南非': 'za', 'south africa': 'za',
  '俄罗斯': 'ru', 'russia': 'ru', 'moscow': 'ru', '莫斯科': 'ru', '乌克兰': 'ua',
  'ukraine': 'ua', 'kyiv': 'ua', 'kiev': 'ua', '基辅': 'ua', '爱尔兰': 'ie',
  'ireland': 'ie', 'dublin': 'ie', '都柏林': 'ie', '挪威': 'no', 'norway': 'no',
  'oslo': 'no', '奥斯陆': 'no', '丹麦': 'dk', 'denmark': 'dk',
  'copenhagen': 'dk', '哥本哈根': 'dk', '奥地利': 'at', 'austria': 'at',
  'vienna': 'at', '维也纳': 'at', '比利时': 'be', 'belgium': 'be',
  'brussels': 'be', '布鲁塞尔': 'be', '捷克': 'cz', 'czech': 'cz',
  'czechia': 'cz', 'prague': 'cz', '布拉格': 'cz', '罗马尼亚': 'ro',
  'romania': 'ro', 'bucharest': 'ro', '布加勒斯特': 'ro', '保加利亚': 'bg',
  'bulgaria': 'bg', 'sofia': 'bg', '索非亚': 'bg', '克罗地亚': 'hr',
  'croatia': 'hr', 'zagreb': 'hr', '萨格勒布': 'hr', '立陶宛': 'lt',
  'lithuania': 'lt', 'vilnius': 'lt', '维尔纽斯': 'lt', '拉脱维亚': 'lv',
  'latvia': 'lv', 'riga': 'lv', '里加': 'lv', '爱沙尼亚': 'ee', 'estonia': 'ee',
  'tallinn': 'ee', '塔林': 'ee', '冰岛': 'is', 'iceland': 'is',
  'reykjavik': 'is', '雷克雅未克': 'is', '葡萄牙': 'pt', 'portugal': 'pt',
  'lisbon': 'pt', '里斯本': 'pt', '希腊': 'gr', 'greece': 'gr', 'athens': 'gr',
  '雅典': 'gr', '匈牙利': 'hu', 'hungary': 'hu', 'budapest': 'hu', '布达佩斯': 'hu',
  '斯洛伐克': 'sk', 'slovakia': 'sk', 'bratislava': 'sk', '斯洛文尼亚': 'si',
  'slovenia': 'si', 'ljubljana': 'si', '新西兰': 'nz', 'new zealand': 'nz',
  'auckland': 'nz', '奥克兰': 'nz', '阿根廷': 'ar', 'argentina': 'ar',
  '布宜诺斯艾利斯': 'ar', '智利': 'cl', 'chile': 'cl', 'santiago': 'cl',
  '圣地亚哥': 'cl', '哥伦比亚': 'co', 'colombia': 'co', 'bogota': 'co',
  '波哥大': 'co', '秘鲁': 'pe', 'peru': 'pe', 'lima': 'pe', '利马': 'pe',
  '埃及': 'eg', 'egypt': 'eg', 'cairo': 'eg', '开罗': 'eg', '尼日利亚': 'ng',
  'nigeria': 'ng', 'lagos': 'ng', '肯尼亚': 'ke', 'kenya': 'ke',
  'nairobi': 'ke', '内罗毕': 'ke', '以色列': 'il', 'israel': 'il',
  'tel aviv': 'il', '特拉维夫': 'il', '沙特': 'sa', 'saudi': 'sa', '沙特阿拉伯': 'sa',
  '利雅得': 'sa', '卡塔尔': 'qa', 'qatar': 'qa', 'doha': 'qa', '多哈': 'qa',
  '科威特': 'kw', 'kuwait': 'kw', '巴基斯坦': 'pk', 'pakistan': 'pk', '卡拉奇': 'pk',
  '孟加拉': 'bd', 'bangladesh': 'bd', 'dhaka': 'bd', '孟加拉国': 'bd', '达卡': 'bd',
  '斯里兰卡': 'lk', 'sri lanka': 'lk', '科伦坡': 'lk', '尼泊尔': 'np', 'nepal': 'np',
  'kathmandu': 'np', '加德满都': 'np', '柬埔寨': 'kh', 'cambodia': 'kh',
  'phnom penh': 'kh', '金边': 'kh', '缅甸': 'mm', 'myanmar': 'mm',
  'burma': 'mm', '仰光': 'mm', '老挝': 'la', 'laos': 'la', 'vientiane': 'la',
  '万象': 'la', '蒙古': 'mn', 'mongolia': 'mn', 'ulaanbaatar': 'mn',
  '乌兰巴托': 'mn', '哈萨克斯坦': 'kz', 'kazakhstan': 'kz', 'almaty': 'kz',
  '阿拉木图': 'kz', '中国': 'cn', 'china': 'cn', 'beijing': 'cn',
  'shanghai': 'cn', '北京': 'cn', '上海': 'cn', '广州': 'cn', '深圳': 'cn',
  '内蒙古': 'cn', '澳门': 'mo', 'macau': 'mo', 'macao': 'mo', '塞尔维亚': 'rs',
  'serbia': 'rs', 'belgrade': 'rs', '贝尔格莱德': 'rs',
};

/// Two-letter tokens that are also plain English words: only read as a
/// country when shouted (IN/US/IT…), leading the name, or carrying a
/// digit (in-01), never mid-sentence ("made in …").
const Set<String> _ambiguousCodes = {
  'in', 'us', 'it', 'at', 'be', 'no', 'my', 'id',
};

/// The flag for a node: "NL-Amsterdam" → 🇳🇱, "香港 01" → 🇭🇰,
/// "V6VPS-HK-V4" → 🇭🇰, otherwise 🌐.
String nodeFlag(String name) => flagForCode(_countryCode(name));

/// The flag emoji for a country code, 🌐 when unknown.
String flagForCode(String? code) {
  if (code == null || code.length != 2) return '🌐';
  return String.fromCharCodes([
    0x1F1E6 + code.codeUnitAt(0) - 0x61,
    0x1F1E6 + code.codeUnitAt(1) - 0x61,
  ]);
}

/// The country code a node name points at, or null.
String? nodeCountryCode(String name) => _countryCode(name);

/// Chinese country/region names for the codes node names commonly carry.
const Map<String, String> _countryNamesZh = {
  'hk': '香港', 'us': '美国', 'jp': '日本', 'gb': '英国', 'de': '德国',
  'kr': '韩国', 'sg': '新加坡', 'in': '印度', 'fr': '法国', 'nl': '荷兰',
  'it': '意大利', 'tw': '台湾', 'ca': '加拿大', 'au': '澳大利亚',
  'ch': '瑞士', 'se': '瑞典', 'fi': '芬兰', 'es': '西班牙', 'pl': '波兰',
  'tr': '土耳其', 'ae': '阿联酋', 'th': '泰国', 'vn': '越南',
  'my': '马来西亚', 'id': '印度尼西亚', 'ph': '菲律宾', 'br': '巴西',
  'mx': '墨西哥', 'za': '南非', 'ru': '俄罗斯', 'ua': '乌克兰',
  'ie': '爱尔兰', 'no': '挪威', 'dk': '丹麦', 'at': '奥地利',
  'be': '比利时', 'cz': '捷克', 'ro': '罗马尼亚', 'bg': '保加利亚',
  'hr': '克罗地亚', 'lt': '立陶宛', 'lv': '拉脱维亚', 'ee': '爱沙尼亚',
  'is': '冰岛', 'pt': '葡萄牙', 'gr': '希腊', 'hu': '匈牙利',
  'sk': '斯洛伐克', 'si': '斯洛文尼亚', 'nz': '新西兰', 'ar': '阿根廷',
  'cl': '智利', 'co': '哥伦比亚', 'pe': '秘鲁', 'eg': '埃及',
  'ng': '尼日利亚', 'ke': '肯尼亚', 'il': '以色列', 'sa': '沙特',
  'qa': '卡塔尔', 'kw': '科威特', 'pk': '巴基斯坦', 'bd': '孟加拉',
  'lk': '斯里兰卡', 'np': '尼泊尔', 'kh': '柬埔寨', 'mm': '缅甸',
  'la': '老挝', 'mn': '蒙古', 'kz': '哈萨克斯坦', 'cn': '中国',
  'mo': '澳门', 'rs': '塞尔维亚',
};

/// Chinese country/region name for an ISO alpha-2 code (case-insensitive).
String? countryNameZh(String? code) {
  if (code == null || code.isEmpty) return null;
  return _countryNamesZh[code.toLowerCase()];
}

/// 「🇭🇰 香港」 for a name, or null when no country reads out of it.
String? nodeCountryLabel(String name) {
  final code = _countryCode(name);
  if (code == null) return null;
  return '${flagForCode(code)} ${_countryNamesZh[code] ?? code.toUpperCase()}';
}

final Map<String, String?> _codeCache = {};

String? _countryCode(String name) {
  if (_codeCache.containsKey(name)) return _codeCache[name];
  final found = _detectCode(name);
  _codeCache[name] = found;
  return found;
}

String? _detectCode(String name) {
  // A relay name ("Serverhost-LAX-via-Oracle-A1-Osaka") carries two
  // places; the country is the exit's, so only the half before the
  // via marker is read. Reading the whole name lets the relay half
  // outrank the exit whenever its place word is longer (osaka, 5,
  // beats lax, 3 — the node landed in the Japan group). The manual
  // "xhosts-UK-via-HK" only grouped right by luck: uk is a keyword,
  // HK a code token from the later tier. _detectCountry in
  // pages/app_node_section.dart does the same; keep the two in step.
  final via = RegExp(
    r'^(.*?)[-_ ]via[-_ ](.+)$',
    caseSensitive: false,
  ).firstMatch(name.trim());
  final s = (via?.group(1) ?? name).trim();
  if (s.isEmpty) return null;
  final lower = s.toLowerCase();

  // 1) Place/country words first, longest match wins: 印度尼西亚 beats
  //    the 印度 inside it, 内蒙古 beats 蒙古, and "osaka" / "hong kong" /
  //    "lax" settle the country before any two-letter code is looked at.
  String? best;
  var bestLen = -1;
  var bestAt = 1 << 30;
  for (final e in _places.entries) {
    final kw = e.key;
    int at;
    if (RegExp(r'^[a-z]').hasMatch(kw)) {
      final pattern = kw.split(' ').map(RegExp.escape).join(r'[\s_-]+');
      final m = RegExp('(^|[^a-z])$pattern(?![a-z])').firstMatch(lower);
      if (m == null) continue;
      at = m.start + (m.group(1)?.length ?? 0);
    } else {
      at = lower.indexOf(kw);
      if (at < 0) continue;
    }
    if (kw.length > bestLen || (kw.length == bestLen && at < bestAt)) {
      best = e.value;
      bestLen = kw.length;
      bestAt = at;
    }
  }
  if (best != null) return best;

  // 2) Bare country-code tokens anywhere in the name (HK, US-01,
  //    hk01, node_JP, the HK in V6VPS-HK-V4), delimited by non-letters;
  //    first one wins. A code glued to more letters (HKcloudx) is not
  //    a code; a code carrying digits (HK01) is.
  var first = true;
  for (final m in RegExp(r'[A-Za-z]+[0-9]*').allMatches(s)) {
    final token = m.group(0)!;
    final letters = RegExp(r'^[A-Za-z]+').firstMatch(token)!.group(0)!;
    final hasDigit = token.length > letters.length;
    if (letters.length <= 3) {
      final code = letters.toLowerCase() == 'uk'
          ? 'gb'
          : letters.toLowerCase();
      if (_alpha2.contains(code)) {
        final shouted = letters == letters.toUpperCase();
        final ambiguous = _ambiguousCodes.contains(letters.toLowerCase());
        if (shouted || hasDigit || first || !ambiguous) return code;
      }
    }
    first = false;
  }

  // 3) Oracle's A1 shape (Oracle-A1, a1-osaka): the user's A1 lives in
  //    Osaka, but a bare "a1" says nothing on its own, so it only
  //    counts next to oracle/osaka. Last, so an explicit place or code
  //    in the name (Oracle-A1-HK) still wins.
  final tokens = {
    for (final m in RegExp(r'[a-z]+[0-9]*').allMatches(lower)) m.group(0)!,
  };
  if (tokens.contains('a1') &&
      (tokens.contains('oracle') || tokens.contains('osaka'))) {
    return 'jp';
  }
  return null;
}
