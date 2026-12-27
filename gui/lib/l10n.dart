// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//
// The panel's words, in English, Chinese and Japanese. The English text is its
// own key: tr('Check') is "Check" in English and what a language's table gives
// for it otherwise, so the code reads as the English panel does, and a string
// a table has no entry for still shows, in English. Another language is
// another value of [Lang] and another table in [tables].

import 'dart:io';

import 'package:flutter/widgets.dart';

import 'theme.dart';

/// A language the panel speaks, in the order the picker offers them. The
/// names are the languages' ISO 639-1 codes, which is how a choice is written
/// down.
enum Lang { en, zh, ja }

/// Each language by its own name, as the picker offers it: someone looking for
/// their language finds it written the way they write it.
const Map<Lang, String> langNames = {
  Lang.en: 'English',
  Lang.zh: '中文',
  Lang.ja: '日本語',
};

/// The panel's language: English until another is chosen. Persisted across
/// launches and watched by [LangScope], so a change re-words the running
/// panel at once.
final ValueNotifier<Lang> lang = ValueNotifier<Lang>(Lang.en);

/// The tables, by language. English is the keys themselves and needs none.
const Map<Lang, Map<String, String>> tables = {Lang.zh: zh, Lang.ja: ja};

final _placeholder = RegExp(r'\{(\w+)\}');

/// [english] in the panel's language, with each `{name}` in it replaced by
/// `args['name']`. A placeholder with no value in [args] is left as it is.
String tr(String english, [Map<String, Object?> args = const {}]) {
  final text = tables[lang.value]?[english] ?? english;
  if (args.isEmpty) return text;
  // One pass over the text: a value that itself holds braces is not read as
  // another placeholder.
  return text.replaceAllMapped(_placeholder, (m) {
    final k = m.group(1)!;
    return args.containsKey(k) ? '${args[k]}' : m.group(0)!;
  });
}

/// parseLang reads what saveLang wrote: a language's code. Anything else is
/// null, and the panel is in English.
Lang? parseLang(String text) {
  final code = text.trim();
  for (final l in Lang.values) {
    if (l.name == code) return l;
  }
  return null;
}

/// Sets [lang] to the language chosen in the panel, or to English when none
/// was chosen yet.
Future<void> loadLang() async {
  Lang? chosen;
  try {
    final f = File(settingsFile('lang'));
    if (await f.exists()) chosen = parseLang(await f.readAsString());
  } catch (_) {
    /* English */
  }
  lang.value = chosen ?? Lang.en;
}

/// Sets [lang] and writes it down. The file is a few bytes, written at once:
/// the choice is on disk before the panel draws its next frame.
void saveLang(Lang value) {
  lang.value = value;
  try {
    final f = File(settingsFile('lang'));
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(value.name);
  } catch (_) {
    /* best effort: the language still applies to this run */
  }
}

/// LangScope rebuilds everything under it when the language changes. tr()
/// reads [lang] directly, not through the widget tree, so a widget that was
/// not rebuilt -- a const one, or one whose parent passed it nothing new --
/// would keep its old words. This marks every element below for a rebuild,
/// which keeps all their state: the polls, the chart's history, an open dialog.
class LangScope extends StatefulWidget {
  final Widget child;
  const LangScope({super.key, required this.child});

  @override
  State<LangScope> createState() => _LangScopeState();
}

class _LangScopeState extends State<LangScope> {
  @override
  void initState() {
    super.initState();
    lang.addListener(_changed);
  }

  @override
  void dispose() {
    lang.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    (context as Element).visitChildren(mark);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The Japanese table: each English text the panel shows, and what it shows
/// for it in Japanese.
const Map<String, String> ja = {
  // The bar across the top, the tray and the look.
  'Service': '運行',
  'Apps': 'アプリ',
  'Names': 'ドメイン',
  'Connections': '接続',
  'Log': 'ログ',
  'Settings': '設定',
  'In service': '運行中',
  'No contact': '応答なし',
  'Stopping': '停止中',
  'Starting': '起動中',
  'Restart service': '再起動',
  'Stop service': '運行停止',
  'Line colour': '路線色',
  'Night service': '夜間運行',
  'dark boards': 'ダークモード',
  'Language': '言語',
  'Close': '閉じる',
  'Minimise': '最小化',
  'Maximise': '最大化',
  'Restore': '元に戻す',
  'Show': '表示',
  'Run at startup': 'スタートアップ時に起動',
  'Quit': '終了',
  'Saved. yamabiko takes its settings when it starts.':
      '保存しました。設定は yamabiko の起動時に反映されます。',
  'Saved. Restart yamabiko for the settings to take effect.':
      '保存しました。設定を反映するには yamabiko を再起動してください。',
  'Later': '後で',
  'yamabiko was asked to stop and still answers':
      'yamabiko に停止を要求しましたが、まだ応答しています',
  'yamabiko could not be stopped: {error}': 'yamabiko を停止できませんでした: {error}',
  'yamabiko could not be started: {error}': 'yamabiko を起動できませんでした: {error}',

  // The service page.
  'Service stopped': '運行停止中',
  'Service suspended': '運転見合わせ',
  'yamabiko was stopped from this panel.': 'yamabiko はこのパネルから停止されました。',
  'yamabiko does not answer at\n{address}':
      '次のアドレスで yamabiko が応答しません:\n{address}',
  'Start service': '運行開始',
  'Try again': '再試行',
  'Starting it asks for administrator rights when its configuration creates a network adapter.':
      '設定でネットワークアダプターを作成する場合は、起動時に管理者権限を求めます。',
  'Start yamabiko with control = "127.0.0.1:9301" in its configuration. Put yamabiko and yamabiko.toml beside this panel and it can be started from here.': '設定に control = "127.0.0.1:9301" を指定して yamabiko を起動してください。yamabiko と yamabiko.toml をこのパネルと同じフォルダーに置くと、ここから起動できます。',
  'Service status': '運行状況',
  'not checked yet': '未確認',
  'as of {time}': '{time} 現在',
  'Check': '確認',
  'in use': '使用中',
  'not checked': '未確認',
  'no answer': '応答なし',
  '{detail} · restart': '{detail} · 要再起動',
  'Changing to {name} …': '{name} へ乗り換え中…',
  'This session is under its post-quantum keys (ML-KEM-768)':
      'このセッションは耐量子鍵 (ML-KEM-768) で保護されています',
  'Connections begun on {name} finish there; new ones go here.':
      '{name} で始まった接続はそちらで完了し、新しい接続はこちらを通ります。',
  '{name} · 1 connection finishing': '{name} · 接続 1 件が完了待ち',
  '{name} · {n} connections finishing': '{name} · 接続 {n} 件が完了待ち',
  'Now at {name}, in {secs} s.': '{name} に乗り換えました ({secs} 秒)。',
  'Now at {name}, in {secs} s. A connection under way finishes at {from}.':
      '{name} に乗り換えました ({secs} 秒)。進行中の接続 1 件は {from} で完了します。',
  'Now at {name}, in {secs} s. {n} connections under way finish at {from}.':
      '{name} に乗り換えました ({secs} 秒)。進行中の接続 {n} 件は {from} で完了します。',
  'Could not reach {name}: nothing changed.': '{name} に到達できませんでした。変更はありません。',
  'The move failed: {error}': '乗り換えに失敗しました: {error}',
  'Move to {name}': '{name} へ乗り換え',
  'yamabiko restarts to move between nodes. The tunnel is down for a few seconds while it does.':
      'ノード間の移動には yamabiko の再起動が必要です。その間、数秒間トンネルが切断されます。',
  'yamabiko moves between nodes when it starts. This records {name} as the node to start on; restart yamabiko to move.': 'yamabiko がノードを移動するのは起動時です。{name} を起動時のノードとして記録します。移動するには yamabiko を再起動してください。',
  'Cancel': 'キャンセル',
  'Restart on {name}': '{name} で再起動',
  'Record': '記録',
  'could not move: {error}': '移動できませんでした: {error}',
  'Tracks': '番線',
  'Lanes': '支線',
  'Closed: {exit} has not answered': '運休中: {exit} から応答がありません',
  'At {on} until {exit} answers': '{exit} の応答まで {on} を経由',
  'Lane {lane} is now at {name}.': '支線 {lane} は {name} 経由になりました。',
  '{n} of {all} in service': '運行中 {n} / {all}',
  'Out of service': '使用停止',
  'Being measured': '測定中',
  'Standby': '待機',
  'What this track carried, last 2 minutes': 'この番線が運んだ量（直近 2 分間）',
  '{n} refused': '拒否 {n} 件',
  '{pct} % lost': '損失 {pct} %',
  'Line': '回線',
  'Traffic': 'トラフィック',
  'to {rate}': '最大 {rate}',
  'last 2 minutes': '直近 2 分間',
  'Down': '下り',
  'Up': '上り',
  '{amount} in all': '累計 {amount}',
  'Round trip': '往復時間',
  'shortest {ms} ms': '最短 {ms} ms',
  'not measured on this session': 'このセッションでは未測定',
  'Capacity': '推定帯域',
  'Lost inbound': '受信損失',
  'Repaired': '修復',
  'of {n}': '/ {n}',
  'Sizes dropped': '破棄されるサイズ',
  'none': 'なし',
  'Largest datagram': '最大データグラム',
  'Upload at most': 'アップロードの上限',
  'Your line\'s upload speed in bits a second, as 30M (k, M, G): what yamabiko sends as streams never goes faster. Empty: found as it goes.': '回線の上り速度（ビット毎秒、30M のように k・M・G で）。yamabiko がストリームで送る速さはこれを超えません。空欄なら自動で見つけます。',
  'Route': '経路',
  'here': 'この端末',
  'hop {n}': 'ホップ {n}',

  // The apps page.
  'Routing by application': 'アプリ別ルーティング',
  'Add app': 'アプリを追加',
  'Add application': 'アプリを追加',
  'executable, e.g. cs2.exe': '実行ファイル名 (例: cs2.exe)',
  'Add': '追加',
  'Drag apps between columns. Direct = bypass tunnel · Smart = overseas DNS + tunnel · Proxy = fully tunnelled.': 'アプリを列の間でドラッグします。直結 = トンネルを経由しない · スマート = 海外 DNS + トンネル · プロキシ = すべてトンネル経由。',
  'Per-app routing ON': 'アプリ別ルーティング: オン',
  'Per-app routing OFF': 'アプリ別ルーティング: オフ',
  'Smart DNS': 'スマート DNS',
  'Smart apps resolve via this overseas resolver (foreign IPs). Direct apps bypass the tunnel, straight out the physical NIC.':
      'スマートのアプリはこの海外リゾルバーで名前を解決します (海外の IP)。直結のアプリはトンネルを経由せず、物理 NIC から直接出ます。',
  'Direct': '直結',
  'bypass tunnel': 'トンネルを経由しない',
  'Smart': 'スマート',
  'overseas DNS + tunnel': '海外 DNS + トンネル',
  'Proxy': 'プロキシ',
  'fully tunnelled': 'すべてトンネル経由',
  'drop apps here': 'ここにアプリをドロップ',

  // The names page.
  'Tunnel': 'トンネル',
  'Blocked': 'ブロック',
  'As its address': 'アドレスに従う',
  'served domestically, by a probe': '国内から配信 (プローブで判定)',
  'served from abroad, by a probe': '国外から配信 (プローブで判定)',
  'served domestically, as the rest of its site': '国内から配信 (同じサイトに合わせて)',
  'served from abroad, as the rest of its site': '国外から配信 (同じサイトに合わせて)',
  'no rule names it': '該当する規則なし',
  'rule {rule}': '規則 {rule}',
  'the rules could not be read: {error}': '規則を読み込めませんでした: {error}',
  '{name}: no rule names it, and it has not been probed yet. It is sorted the first time it is asked.':
      '{name}: 該当する規則がなく、まだプローブもされていません。最初に問い合わせがあったときに振り分けられます。',
  'Saved. The rules are in effect.': '保存しました。規則は適用されています。',
  'Names are not sorted': 'ドメイン名は振り分けられていません',
  'Every name goes the way its address goes. The names desk is off, or yamabiko runs as a local proxy, where there is none.': 'どのドメイン名も、そのアドレスと同じ経路を通ります。ドメイン名の振り分けがオフになっているか、振り分けのないローカルプロキシとして yamabiko が動作しています。',
  'Turn it on (takes a restart)': 'オンにする (再起動が必要)',
  'no contact': '応答なし',
  'sorted at the DNS question': 'DNS の問い合わせで振り分け',
  'questions': '件',
  '{n} sorted by a probe': 'うちプローブで判定 {n} 件',
  '{n} IPv6 questions answered empty': 'IPv6 の問い合わせ {n} 件に空の応答',
  'Probes': 'プローブ',
  '{n} names went as their site · {checked} answers checked, {corrected} put right':
      'サイトに合わせて振り分け {n} 件 · 応答の再確認 {checked} 件、訂正 {corrected} 件',
  '{n} names went as their site': 'サイトに合わせて振り分け {n} 件',
  'Routes made': '作成したルート',
  '{out} out, {in} in, {failed} failed': 'トンネル外 {out}、トンネル内 {in}、失敗 {failed}',
  '{out} out, {in} in': 'トンネル外 {out}、トンネル内 {in}',
  'Which way would a name go?': 'ドメイン名の行き先を調べる',
  'Ask': '調べる',
  'Rules': '規則',
  'Sort names no rule names': '規則にない名前も振り分ける',
  'The most specific rule wins, in whatever order they stand: a name, then the longest suffix, then a keyword. A list is a file of names beside yamabiko.toml.': '並び順に関係なく、最も具体的な規則が優先されます。名前の完全一致、最長のサフィックス、キーワードの順です。リストは yamabiko.toml と同じフォルダーにあるドメイン名のファイルです。',
  'Keep what probes found across restarts, encrypted for this user alone. Turned off, what was kept is deleted.':
      'プローブの結果を再起動後も保持します (このユーザーだけが読めるよう暗号化)。オフにすると、保持していた結果は削除されます。',
  'Add a rule': '規則を追加',
  'Save rules': '規則を保存',
  'Remove': '削除',
  'Lately': '最近',
  '{n} names': '{n} 件',
  'No name asked yet.': 'まだ問い合わせはありません。',
  'a route into the tunnel': 'トンネル内へのルート',
  'a route out of the tunnel': 'トンネル外へのルート',

  // The connections page.
  '{n} open': '{n} 件',
  '{shown} of {n} open': '{n} 件中 {shown} 件',
  'Program or address': 'プログラムまたはアドレス',
  'no attributable connections': 'プログラムを特定できる接続はありません',
  'none of them has that in it': '一致する接続はありません',

  // The log page.
  '1 line': '1 行',
  '{n} lines': '{n} 行',
  '{shown} of {n} lines': '{n} 行中 {shown} 行',
  'Find in the log': 'ログを検索',
  'Follow': '自動スクロール',
  'Copy what is shown': '表示中の行をコピー',
  'yamabiko does not answer': 'yamabiko が応答しません',
  'nothing logged yet': 'まだログはありません',
  'no line has that in it': '一致する行はありません',

  // The devices page.
  'Devices': 'デバイス',
  'no SOCKS5 entry': 'SOCKS5 入口なし',
  'SOCKS5 entry at {address}': 'SOCKS5 入口: {address}',
  'Phones, televisions and other machines on this network can use the tunnel through this one, by its SOCKS5 entry. With no keys, any device on the network may. Once there is a key, every device but this machine has to give one.': '同じネットワークにあるスマートフォンやテレビなどの機器は、このマシンの SOCKS5 入口を通してトンネルを利用できます。キーがない間は、ネットワーク上のどの機器でも利用できます。キーを 1 つでも作成すると、このマシン以外のすべての機器にキーが必要になります。',
  'This yamabiko runs as a network adapter and has no SOCKS5 entry, so there is nothing for a device to connect to. A machine that shares its tunnel runs with socks-listen (for example 0.0.0.0:1080) in place of tun-addr.': 'この yamabiko はネットワーク アダプターとして動作しており、SOCKS5 入口がないため、ほかの機器の接続先がありません。トンネルを共有するマシンでは、tun-addr の代わりに socks-listen (例: 0.0.0.0:1080) を設定して実行します。',
  'The entry listens at {address}, which only this machine reaches. For other devices, set socks-listen to an address the network reaches, for example 0.0.0.0:1080, and restart.': '入口は {address} で待ち受けており、このマシンからしか到達できません。ほかの機器から使うには、socks-listen をネットワークから到達できるアドレス (例: 0.0.0.0:1080) に設定して再起動してください。',
  'A key for a device': '機器用のキー',
  'phone, tv, laptop …': 'phone、tv、laptop …',
  'Make a key': 'キーを作成',
  'A name is letters, digits, - and _: the device the key is for, such as phone or tv.':
      '名前に使えるのは英数字と - と _ です。phone や tv のように、キーを使う機器の名前を付けます。',
  'A key for {name} is made, and in effect.': '{name} のキーを作成しました。すでに有効です。',
  'The first key closes the entry to every device that has none.':
      '最初のキーを作成すると、キーのない機器はすべて入口を使えなくなります。',
  'One key for each device: revoking it shuts out that device alone.':
      'キーは機器ごとに 1 つです。失効させると、その機器だけが使えなくなります。',
  'Keys': 'キー',
  '{n} devices': '{n} 台',
  'No keys yet.': 'キーはまだありません。',
  'Revoke': '失効',
  'Revoke the key of {name}?': '{name} のキーを失効させますか?',
  'This is the last key. With no keys, any device on this network may use the entry without one.':
      'これが最後のキーです。キーがなくなると、このネットワーク上のどの機器もキーなしで入口を使えるようになります。',
  'The device is shut out within seconds. The other keys stay as they are.':
      'この機器は数秒以内に使えなくなります。ほかのキーはそのままです。',
  'The key of {name} is revoked.': '{name} のキーを失効させました。',
  'There is no address to give this device yet: the entry is not one other devices reach, or this machine is on no private network now.':
      'この機器に伝えるアドレスがまだありません。入口にほかの機器から到達できないか、このマシンが現在プライベート ネットワークに接続していません。',
  'QR code': 'QR コード',
  'no code': 'コードなし',
  'Server': 'サーバー',
  'Port': 'ポート',
  'User name': 'ユーザー名',
  'Password': 'パスワード',
  'Copy the link': 'リンクをコピー',
  'Copy the key': 'キーをコピー',
  'The link is copied.': 'リンクをコピーしました。',
  'The key is copied.': 'キーをコピーしました。',
  'Cover the key': 'キーを隠す',
  'Scan the code with the device, or type these into its proxy settings. The key is the password.':
      '機器でコードを読み取るか、機器のプロキシ設定にこれらを入力します。キーがパスワードです。',
  // The settings page.
  'Form': 'フォーム',
  'Raw TOML': 'TOML を直接編集',
  'Subscription': 'サブスクリプション',
  'Test': 'テスト',
  'Reload': '再読み込み',
  'Save': '保存',
  'saved': '保存しました',
  'load failed: {error}': '読み込みに失敗しました: {error}',
  'Retry loading config': '設定を再読み込み',
  'Address': 'アドレス',
  'https://… a list of tsubasa:// nodes': 'https://… (tsubasa:// ノードの一覧)',
  '1 node from it, last fetched {when}': 'ここからのノード 1 件、最終取得 {when}',
  '{n} nodes from it, last fetched {when}': 'ここからのノード {n} 件、最終取得 {when}',
  'never': 'なし',
  'Fetching replaces the nodes this subscription gave before with the ones it gives now. Nodes added by hand stay.':
      '取得すると、このサブスクリプションから以前に追加されたノードが最新のものに置き換わります。手動で追加したノードはそのまま残ります。',
  'Fetch': '取得',
  'Update': '更新',
  'fetching the subscription…': 'サブスクリプションを取得しています…',
  'fetched': '取得しました',
  'the subscription could not be fetched: {error}':
      'サブスクリプションを取得できませんでした: {error}',
  'testing nodes…': 'ノードをテストしています…',
  'no nodes configured': 'ノードが設定されていません',
  'node test failed: {error}': 'ノードのテストに失敗しました: {error}',
  'Transport': 'トランスポート',
  'Paths': '経路数',
  'Obfuscation': '難読化',

  // The settings page, section by section.
  '{look} look': '{look} の外形',
  'obfuscated': '難読化あり',
  'A server needs a name.': 'サーバーには名前が必要です。',
  'The address is host:port, as in example.org:443.':
      'アドレスは host:port の形で指定します (例: example.org:443)。',
  'The look needs the name of the site to ask for.': '外形には、要求するサイト名が必要です。',
  'The QUIC look goes over UDP.': 'QUIC の外形は UDP で使います。',
  'The TLS look goes under TCP headers.': 'TLS の外形は TCP ヘッダーの下で使います。',
  '{what} takes a whole number.': '「{what}」には整数を入力してください。',
  'An exit needs a name and an address.': '出口には名前とアドレスが必要です。',
  'A lane needs a name and a server.': '支線には名前とサーバーが必要です。',
  'Name the resolvers the adapter is to have, or choose the usual ones.':
      'アダプターに設定するリゾルバーを指定するか、「既定のもの」を選んでください。',
  'The sizes dropped are two numbers, the smaller first.':
      '破棄されるサイズは 2 つの数値で、小さいほうを先に指定します。',
  'The loss to be left is a percentage, such as 0.1.':
      '残してよい損失率はパーセントで指定します (例: 0.1)。',
  'Servers': 'サーバー',
  'Routing': '経路',
  'Adapter or proxy': 'アダプター／プロキシ',
  'Wire': '伝送',
  'Loss repair': '損失の修復',
  'Upkeep': '保守',
  'As it is: {list}': '現在の設定: {list}',
  'yamabiko starts on this one': 'yamabiko はこれで起動します',
  'Start on this one': 'これで起動する',
  'Add servers by their links': 'リンクでサーバーを追加',
  'tsubasa://… one link to a line': 'tsubasa://… (1 行に 1 リンク)',
  'Each has its own address, password and way through. yamabiko starts on the one marked; the Service page moves between them.':
      'サーバーごとにアドレス、パスワード、通し方があります。yamabiko は印の付いたもので起動し、「運行」ページで切り替えられます。',
  'from the subscription': 'サブスクリプションから',
  'Edit': '編集',
  'added when saved': '保存時に追加',
  'Add a server': 'サーバーを追加',
  'Add by link': 'リンクで追加',
  'Exits that share one password': 'パスワードを共有する出口',
  'With servers above, these are not used.': '上にサーバーがある場合、これらは使われません。',
  'The plain way: a name and an address each, with the password below and the transport of the Wire section.':
      '簡単な方法: 出口ごとに名前とアドレスだけを書き、下のパスワードと「伝送」の転送方式を使います。',
  'name': '名前',
  'Add an exit': '出口を追加',
  'One is set. It is not shown; type another to change it.':
      '設定済みです。表示はされません。変更するには新しいものを入力してください。',
  'None is set. Exits need it, and a server whose link carries none.':
      '未設定です。出口と、リンクにパスワードのないサーバーに必要です。',
  'unchanged': '変更なし',
  'the pre-shared key': '事前共有キー',
  'What stays off the tunnel': 'トンネルを通さないもの',
  'Home country': '本拠の国',
  'The networks registered to it are kept off the tunnel, and names are sorted as for a client there.':
      'その国に登録されたネットワークはトンネルを通さず、名前はその国のクライアントとして振り分けます。',
  'IPv6': 'IPv6',
  'Refused, applications fall back to IPv4 and nothing goes round the tunnel; left alone, IPv6 goes out as it would without yamabiko. Through the tunnel, the adapter needs an IPv6 address after its IPv4 one, in the network the server gives its clients, and what goes direct goes by IPv4.': '拒否すると、アプリは IPv4 に切り替わり、トンネルを迂回する通信はなくなります。任せると、IPv6 は yamabiko がないときと同じように出ていきます。トンネル経由にする場合は、アダプターの IPv4 アドレスの後ろに IPv6 アドレス（サーバーがクライアントに割り当てるネットワークのもの）を書きます。直結するものは IPv4 で通ります。',
  'Refused while the tunnel is up': 'トンネル稼働中は拒否',
  'Left to the network': 'ネットワークに任せる',
  'Through the tunnel': 'トンネル経由',
  'Networks that go direct as well': 'ほかに直結するネットワーク',
  'Ranges to keep off the tunnel beside the list above: a home network, an office.':
      '上の一覧のほかにトンネルを通さない範囲 (自宅や職場のネットワークなど)。',
  'Rules about addresses': 'アドレスの規則',
  'A range, and where it goes. Rules about names are on the Names page.':
      '範囲と、その行き先。ドメイン名の規則は「ドメイン」ページにあります。',
  'A lane is a name for a choice of server. A rule that ends in the name sends what it rules by that server; the rest goes by the one in use. Lanes need servers and the adapter.': '支線は、サーバーの選択に付ける名前です。末尾がその名前の規則は、対象をそのサーバー経由で送り、ほかは使用中のサーバーを通ります。支線にはサーバーとアダプターが必要です。',
  'a server': 'サーバーを選択',
  'Add a lane': '支線を追加',
  'Resolvers for the adapter': 'アダプターのリゾルバー',
  'Where names are asked': 'ドメイン名の問い合わせ先',
  'The adapter is given resolvers so that names are asked through the tunnel and not at whichever resolver the network hands out.':
      'アダプターにリゾルバーを設定すると、ドメイン名の問い合わせはネットワークが配るリゾルバーではなく、トンネル経由で行われます。',
  'The usual ones': '既定のもの',
  'These': '指定する',
  'The system\'s, left as they are': 'システムの設定のまま',
  'Sorting names': 'ドメイン名の振り分け',
  'With the adapter, yamabiko reads the DNS questions and sends each name the way its rule says. The rules are on the Names page.': 'アダプター使用時、yamabiko は DNS の問い合わせを読み、ドメイン名ごとに規則どおりに振り分けます。規則は「ドメイン」ページにあります。',
  'Sort names': 'ドメイン名で振り分ける',
  'Off, names are not looked at: addresses alone decide what goes where.':
      'オフにするとドメイン名は見ず、アドレスだけで行き先を決めます。',
  'A probe through the tunnel asks what a client on a domestic network would be told, and the name goes direct where the answer is domestic.':
      'トンネル経由のプローブで、国内ネットワークのクライアントならどう答えられるかを尋ね、答えが国内なら直結にします。',
  'Keep what probes found': 'プローブの結果を保存',
  'Across restarts, encrypted for this user alone. Turned off, what was kept is deleted.':
      '再起動後も保持し、このユーザー専用に暗号化します。オフにすると、保存済みのものは削除されます。',
  'Who is asked': '問い合わせ先',
  'Resolvers for names that go direct': '直結するドメイン名のリゾルバー',
  'Asked outside the tunnel. An address, or an https:// address to ask over HTTPS.':
      'トンネルの外で問い合わせます。アドレス、または HTTPS で問い合わせる https:// のアドレスを書きます。',
  'Resolvers for probes': 'プローブ用のリゾルバー',
  'Asked through the tunnel. They must honour the client-subnet option. An https:// address is asked over HTTPS, and is written with an address for its host.': 'トンネル経由で問い合わせます。クライアントサブネット (ECS) オプションに対応している必要があります。https:// のアドレスは HTTPS で問い合わせ、ホストはアドレスで書きます。',
  'The network a probe asks for': 'プローブで名乗るネットワーク',
  'A domestic network, /16 to /24: the probe asks what a client there would be told.':
      '国内のネットワーク (/16〜/24)。プローブは、そこのクライアントならどう答えられるかを尋ねます。',
  'Lists': 'リスト',
  'Lists at an address are fetched again after': 'アドレスで指定したリストを取り直す間隔',
  'A rule may name a list by its https address. A copy is kept, and fetched again once it is this old. 0 fetches a list once and keeps it.': 'ルールではリストを https のアドレスで指定できます。控えを保存し、この時間が過ぎると取り直します。0 なら一度だけ取得してそのまま使います。',
  'Answers kept past their time': '期限切れの応答を使い続ける時間',
  'An answer through the tunnel is given again this long after it ran out, while a new one is fetched. 0 keeps none.':
      'トンネル経由の応答は、期限が切れてもこの時間だけ再利用し、その間に新しい応答を取得します。0 なら保持しません。',
  'How this machine uses the tunnel': 'このマシンでのトンネルの使い方',
  'Mode': 'モード',
  'A SOCKS5 and HTTP proxy: what is pointed at it goes through the tunnel, the rest does not. No administrator rights.':
      'SOCKS5／HTTP プロキシ: それに向けた通信だけがトンネルを通ります。管理者権限は不要です。',
  'A network adapter: everything on this machine goes through the tunnel but what the routing keeps direct. Needs administrator rights.':
      'ネットワークアダプター: 経路設定で直結にしたもの以外、このマシンのすべての通信がトンネルを通ります。管理者権限が必要です。',
  'Adapter': 'アダプター',
  'The proxy': 'プロキシの設定',
  'Listens at': '待ち受けアドレス',
  '127.0.0.1 serves this machine alone. 0.0.0.0 serves the devices on its private networks too: the Devices page gives each a key.': '127.0.0.1 はこのマシン専用です。0.0.0.0 にすると、同じプライベートネットワークの機器も使えます。「デバイス」ページで機器ごとにキーを発行します。',
  'Networks served beside the private ones': 'プライベートネットワーク以外に提供するネットワーク',
  'Beyond the private networks a key is always asked.':
      'プライベートネットワークの外では、必ずキーを求めます。',
  'Devices that need no key': 'キーが不要な機器',
  'For what cannot give one: a television, a console.':
      'キーを入力できない機器 (テレビやゲーム機) 用です。',
  'The adapter': 'アダプターの設定',
  'This machine\'s address inside the tunnel, with its network. Each client of an exit has its own. With IPv6 through the tunnel, its IPv6 address follows after a comma: 10.9.0.2/24,fd09::2/64.': 'トンネル内でのこのマシンのアドレスとネットワーク。同じ出口のクライアントはそれぞれ別のものを使います。IPv6 をトンネル経由にする場合は、カンマの後ろに IPv6 アドレスを書きます：10.9.0.2/24,fd09::2/64。',
  'Name': '名前',
  'What the system calls the adapter.': 'システム上でのアダプター名。',
  'Largest packet': '最大パケット',
  'The adapter\'s MTU: what an application\'s packet may measure before the tunnel wraps it.':
      'アダプターの MTU。トンネルが包む前の、アプリのパケットの最大サイズです。',
  'Gateway for the devices at home': '家庭内機器のゲートウェイ',
  'On Linux. A device that takes this machine as its gateway is carried as this machine\'s own traffic is.':
      'Linux のみ。このマシンをゲートウェイにした機器の通信は、このマシン自身の通信と同じように運ばれます。',
  'Carry the devices that route through this machine': 'このマシンを経由する機器を運ぶ',
  'Set the device\'s gateway and DNS server to this machine\'s address, by hand or in the router.':
      '機器のゲートウェイと DNS サーバーを、手動またはルーターでこのマシンのアドレスに設定します。',
  'Their networks': '機器のネットワーク',
  'Left empty: the private networks this machine is on.':
      '空欄の場合: このマシンが属するプライベートネットワーク。',
  'Streams': 'ストリーム',
  'For an exit that takes streams. Others are served as packets whatever is set here.':
      'ストリームに対応した出口向けです。それ以外の出口には、ここの設定にかかわらずパケットで送ります。',
  'TCP as streams': 'TCP をストリームで送る',
  'A TCP connection ends here and the exit opens its own, the long way carried by the stream layer. Off, it goes as packets through the tunnel.':
      'TCP 接続はここで終端し、出口が別の接続を開きます。長い区間はストリーム層が運びます。オフにすると、パケットのままトンネルを通ります。',
  'UDP as datagrams on streams': 'UDP をストリーム上のデータグラムで送る',
  'Sent once, where the tunnel\'s repair would recover a lost packet: off unless the exit needs it.':
      '送信は 1 回だけで、トンネルのように失われたパケットを修復しません。出口が必要としない限りオフにします。',
  'Transport and disguise': '転送方式と偽装',
  'For the exits that share one password. A server has its own, set where the server is.':
      'パスワードを共有する出口向けです。サーバーはそれぞれ独自の設定を持ち、サーバーの項目で設定します。',
  'UDP unless the path does not pass it.': '経路が UDP を通さない場合を除き、UDP を使います。',
  'Fake-TCP': 'fake-TCP',
  'UDP, then fake-TCP if it stops': 'UDP、止まったら fake-TCP',
  'Every datagram keyed by the password, with no fixed bytes. Set on both ends; a public server needs it or a look.':
      'すべてのデータグラムをパスワードで変形し、固定のバイト列を残しません。両端で設定します。公開サーバーにはこれか外形が必要です。',
  'Each datagram begins': '各データグラムの先頭',
  'As a TLS record does, or with nothing fixed.':
      'TLS レコードのようにするか、固定の内容を置きません。',
  'With nothing fixed': '固定の内容なし',
  'As a TLS record': 'TLS レコード風',
  'Look': '外形',
  'None': 'なし',
  'The site the look asks for': '外形が要求するサイト',
  'The name the server was given for its look.': 'サーバー側で外形に設定したサイト名。',
  'Paths and sessions': '経路とセッション',
  'Sockets to the server, each with its own source port. Routers send different ports over different links, which lose differently: the ones that lose least are used. UDP only.': 'サーバーへのソケット数で、それぞれ別の送信元ポートを使います。ルーターはポートごとに別のリンクへ送り、損失も異なるため、損失の少ないものを使います。UDP のみ。',
  'A new session about every': '新しいセッションに切り替える間隔 (おおよそ)',
  'From fresh source ports, with a handshake of its own; connections go on across it. Empty: never.':
      '新しい送信元ポートと独自のハンドシェイクで作り直します。接続はそのまま続きます。空欄: 切り替えない。',
  'Keepalive every': 'キープアライブの間隔',
  'What an idle session sends so that the path keeps it.':
      'アイドル中のセッションを経路に保持させるために送ります。',
  'What may go on the wire at most.': '回線に送れる最大サイズ。',
  'Sizes the path drops': '経路が破棄するサイズ',
  'Sizes to keep out of': '避けるサイズ',
  'Some paths drop datagrams of certain sizes. Found: yamabiko measures which and sends around them.':
      '経路によっては特定のサイズのデータグラムを破棄します。「自動検出」では、yamabiko がそのサイズを測って避けます。',
  'Found': '自動検出',
  'A datagram of a dropped size': '破棄されるサイズのデータグラム',
  'Padded past the sizes, or split under them.': 'それより大きくなるまで詰めるか、小さく分割します。',
  'Whichever costs less': 'コストの小さいほう',
  'Is padded': '詰める',
  'Is split': '分割する',
  'Keep measuring': '測定を続ける',
  'The sizes dropped are found at the start and followed as they change.':
      '破棄されるサイズを起動時に調べ、変化に追従します。',
  'Find the largest size that passes whole': '分割されずに通る最大サイズを探す',
  'So that nothing is fragmented on the way.': '途中で断片化されないようにします。',
  'Put packets back in order': 'パケットの順序を戻す',
  'A path that reorders makes the TCP inside resend for nothing. Packets in order are not held.':
      '順序が入れ替わる経路では、内側の TCP が無駄に再送します。順序どおりのパケットは保留しません。',
  'Repair packets': '修復パケット',
  'Lost packets are rebuilt from repair packets sent beside them, with no wait for a resend. Set on both ends.':
      '失われたパケットを、一緒に送る修復パケットから再構成し、再送を待ちません。両端で設定します。',
  'Send repair packets': '修復パケットを送る',
  'As many as the loss measured calls for.': '測定した損失に応じた数を送ります。',
  'Packets to a group': '1 グループのパケット数',
  'Repairs are made over groups of this many.': '修復パケットはこの数ごとのグループに対して作られます。',
  'Repairs to a group at least': '1 グループあたりの最小修復数',
  'Sent even while nothing is lost. 0 leaves a clean path without them.':
      '損失がなくても送ります。0 なら、損失のない経路では送りません。',
  'Loss to be left after repair': '修復後に残してよい損失率',
  'What this end may still lose: repairs are added until the loss measured comes under it. Empty: the program\'s own figure.':
      'この端でなお失ってよい割合です。測定した損失がこれを下回るまで修復を増やします。空欄: プログラムの既定値。',
  'Ask again for what repair could not rebuild': '修復できなかった分を再要求する',
  'The other end sends fresh repairs for a group that is still short.':
      'まだ足りないグループに対して、相手側が新しい修復パケットを送ります。',
  'Pacing': 'ペーシング',
  'Experimental. Set on both ends.': '実験的機能です。両端で設定します。',
  'Pace by delay': '遅延に基づいてペーシングする',
  'The rate follows the delay the path adds and not its loss.':
      '送信レートは損失ではなく、経路が加える遅延に従います。',
  'Hold a share against flows that fill buffers': 'バッファーを埋めるフローに対して取り分を保つ',
  'Where others on the path send until it drops.':
      '経路上のほかのフローが破棄されるまで送り続ける場合に使います。',
  'This panel and other tools': 'このパネルとほかのツール',
  'Control address': '制御アドレス',
  'Where yamabiko answers this panel and other tools. The panel asks at {address}: at another it no longer finds yamabiko.': 'yamabiko がこのパネルやほかのツールに応答するアドレスです。パネルは {address} に問い合わせるため、別のアドレスにすると yamabiko を見つけられなくなります。',
  'Metrics address': 'メトリクスのアドレス',
  'Figures for Prometheus at /metrics. Empty: none.':
      'Prometheus 用の数値を /metrics で提供します。空欄: 提供しない。',
  'Say more in the log': 'ログを詳しくする',
  'Every decision, for finding a fault.': '不具合の調査用に、すべての判断を記録します。',
  'On a timer': '定期的に行うこと',
  'Tune repair and pacing again every': '修復とペーシングを再調整する間隔',
  'Their settings are tried one after another on the path as it is and the best is kept, again this often. Empty: never.':
      '今の経路で設定を順に試し、最も良いものを残します。この間隔で繰り返します。空欄: 行わない。',
  'Write the path\'s figures to the log every': '経路の数値をログに書く間隔',
  'Loss, delay and what repair did, as a summary. Empty: never.':
      '損失、遅延、修復の結果をまとめて書きます。空欄: 書かない。',
  'seconds': '秒',
  'minutes': '分',
  'hours': '時間',
  'Another server has that name.': '同じ名前のサーバーがあります。',
  'Hide': '隠す',
  'what to call it': '呼び名',
  'Empty: the password the exits share.': '空欄: 出口と共有するパスワード。',
  'Disguise': '偽装',
  'Done': '完了',

  // The settings page, section by section.
  'As a proxy yamabiko does not go by servers yet: it goes by the exits below. Servers are for the adapter.':
      'プロキシとして使う場合、yamabiko はまだサーバーを使えません。下の出口を使います。サーバーはアダプター用です。',
  'As a proxy yamabiko does not go by servers yet: it needs an exit that shares the password, and the servers have to be taken out before this is saved.': 'プロキシとして使う場合、yamabiko はまだサーバーを使えません。パスワードを共有する出口が必要で、保存する前にサーバーを取り除く必要があります。',
  'Further ways (also) go over UDP to the server itself, not beside a relay chain.':
      '追加の経路（also）は UDP でサーバー自体へ向かいます。中継チェーンとは併用できません。',
  'A session opens as a browser\'s handshake to a site, in the obfuscation\'s place: QUIC over UDP, TLS under TCP headers.':
      'セッションは難読化の代わりに、サイトへのブラウザのハンドシェイクとして開きます：UDP 上の QUIC、TCP ヘッダーの下の TLS。',
  'Further ways (also)': '追加の経路（also）',
  'Other addresses of the same server, by commas: a bare address takes its ports, an address with a port is that way only.':
      '同じサーバーの他のアドレスをカンマ区切りで：アドレスだけならサーバーのポートを使い、ポート付きはその経路だけです。',
};

/// The Chinese table (Simplified), key for key what the Japanese one has.
const Map<String, String> zh = {
  // The bar across the top, the tray and the look.
  'Service': '运行',
  'Apps': '应用',
  'Names': '域名',
  'Connections': '连接',
  'Log': '日志',
  'Settings': '设置',
  'In service': '运行中',
  'No contact': '无响应',
  'Stopping': '正在停止',
  'Starting': '正在启动',
  'Restart service': '重新启动',
  'Stop service': '停止运行',
  'Line colour': '线路颜色',
  'Night service': '夜间运行',
  'dark boards': '深色模式',
  'Language': '语言',
  'Close': '关闭',
  'Minimise': '最小化',
  'Maximise': '最大化',
  'Restore': '还原',
  'Show': '显示',
  'Run at startup': '开机启动',
  'Quit': '退出',
  'Saved. yamabiko takes its settings when it starts.':
      '已保存。设置在 yamabiko 启动时生效。',
  'Saved. Restart yamabiko for the settings to take effect.':
      '已保存。重新启动 yamabiko 后设置生效。',
  'Later': '稍后',
  'yamabiko was asked to stop and still answers': '已要求 yamabiko 停止，但它仍在响应',
  'yamabiko could not be stopped: {error}': '无法停止 yamabiko：{error}',
  'yamabiko could not be started: {error}': '无法启动 yamabiko：{error}',
  // The service page.
  'Service stopped': '已停止运行',
  'Service suspended': '运行中断',
  'yamabiko was stopped from this panel.': 'yamabiko 已从本面板停止。',
  'yamabiko does not answer at\n{address}': 'yamabiko 在以下地址没有响应：\n{address}',
  'Start service': '开始运行',
  'Try again': '重试',
  'Starting it asks for administrator rights when its configuration creates a network adapter.':
      '如果配置需要创建网络适配器，启动时会请求管理员权限。',
  'Start yamabiko with control = "127.0.0.1:9301" in its configuration. Put yamabiko and yamabiko.toml beside this panel and it can be started from here.': '请在配置中写上 control = "127.0.0.1:9301" 再启动 yamabiko。把 yamabiko 和 yamabiko.toml 放在本面板的同一文件夹里，就能从这里启动。',
  'Service status': '运行状况',
  'not checked yet': '尚未检查',
  'as of {time}': '截至 {time}',
  'Check': '检查',
  'in use': '使用中',
  'not checked': '未检查',
  'no answer': '无响应',
  '{detail} · restart': '{detail} · 需重启',
  'Changing to {name} …': '正在换乘到 {name}…',
  'This session is under its post-quantum keys (ML-KEM-768)':
      '本会话已受抗量子密钥 (ML-KEM-768) 保护',
  'Connections begun on {name} finish there; new ones go here.':
      '在 {name} 上开始的连接会在那边走完，新连接走这里。',
  '{name} · 1 connection finishing': '{name} · 1 个连接待完成',
  '{name} · {n} connections finishing': '{name} · {n} 个连接待完成',
  'Now at {name}, in {secs} s.': '已换乘到 {name}（{secs} 秒）。',
  'Now at {name}, in {secs} s. A connection under way finishes at {from}.':
      '已换乘到 {name}（{secs} 秒）。1 个进行中的连接将在 {from} 上走完。',
  'Now at {name}, in {secs} s. {n} connections under way finish at {from}.':
      '已换乘到 {name}（{secs} 秒）。{n} 个进行中的连接将在 {from} 上走完。',
  'Could not reach {name}: nothing changed.': '无法到达 {name}，没有任何改变。',
  'The move failed: {error}': '换乘失败：{error}',
  'Move to {name}': '换乘到 {name}',
  'yamabiko restarts to move between nodes. The tunnel is down for a few seconds while it does.':
      '在节点之间移动需要重新启动 yamabiko，期间隧道会中断几秒。',
  'yamabiko moves between nodes when it starts. This records {name} as the node to start on; restart yamabiko to move.':
      'yamabiko 在启动时才会更换节点。这里把 {name} 记为启动节点；重新启动 yamabiko 后生效。',
  'Cancel': '取消',
  'Restart on {name}': '在 {name} 上重新启动',
  'Record': '记录',
  'could not move: {error}': '无法移动：{error}',
  'Tracks': '股道',
  'Lanes': '分线',
  'Closed: {exit} has not answered': '停运：{exit} 没有应答',
  'At {on} until {exit} answers': '暂走 {on}，等待 {exit} 应答',
  'Lane {lane} is now at {name}.': '分线 {lane} 已改走 {name}。',
  '{n} of {all} in service': '{n} / {all} 运行中',
  'Out of service': '停用',
  'Being measured': '测量中',
  'Standby': '备用',
  'What this track carried, last 2 minutes': '这条股道最近 2 分钟承载的流量',
  '{n} refused': '已拒绝 {n} 个包',
  '{pct} % lost': '丢包 {pct} %',
  'Line': '线路',
  'Traffic': '流量',
  'to {rate}': '最高 {rate}',
  'last 2 minutes': '最近 2 分钟',
  'Down': '下行',
  'Up': '上行',
  '{amount} in all': '累计 {amount}',
  'Round trip': '往返时间',
  'shortest {ms} ms': '最短 {ms} ms',
  'not measured on this session': '本会话尚未测量',
  'Capacity': '估计带宽',
  'Lost inbound': '入站丢包',
  'Repaired': '已修复',
  'of {n}': '/ {n}',
  'Sizes dropped': '被丢弃的包长',
  'none': '无',
  'Largest datagram': '最大数据报',
  'Upload at most': '上传上限',
  'Your line\'s upload speed in bits a second, as 30M (k, M, G): what yamabiko sends as streams never goes faster. Empty: found as it goes.':
      '线路的上行速度（比特每秒，写成 30M 这样，单位 k、M、G）。yamabiko 以流发送的速度不会超过它。留空则自动测定。',
  'Route': '路径',
  'here': '本机',
  'hop {n}': '第 {n} 跳',
  // The apps page.
  'Routing by application': '按应用分流',
  'Add app': '添加应用',
  'Add application': '添加应用',
  'executable, e.g. cs2.exe': '可执行文件名，例如 cs2.exe',
  'Add': '添加',
  'Drag apps between columns. Direct = bypass tunnel · Smart = overseas DNS + tunnel · Proxy = fully tunnelled.':
      '在各列之间拖动应用。直连 = 不经隧道 · 智能 = 境外 DNS + 隧道 · 代理 = 全部走隧道。',
  'Per-app routing ON': '按应用分流：开',
  'Per-app routing OFF': '按应用分流：关',
  'Smart DNS': '智能 DNS',
  'Smart apps resolve via this overseas resolver (foreign IPs). Direct apps bypass the tunnel, straight out the physical NIC.':
      '“智能”应用通过这个境外解析器解析域名（得到境外 IP）。“直连”应用不经隧道，直接从物理网卡出去。',
  'Direct': '直连',
  'bypass tunnel': '不经隧道',
  'Smart': '智能',
  'overseas DNS + tunnel': '境外 DNS + 隧道',
  'Proxy': '代理',
  'fully tunnelled': '全部走隧道',
  'drop apps here': '把应用拖到这里',
  // The names page.
  'Tunnel': '隧道',
  'Blocked': '已拦截',
  'As its address': '按地址',
  'served domestically, by a probe': '由境内提供（探测判定）',
  'served from abroad, by a probe': '由境外提供（探测判定）',
  'served domestically, as the rest of its site': '由境内提供（与同站点一致）',
  'served from abroad, as the rest of its site': '由境外提供（与同站点一致）',
  'no rule names it': '没有匹配的规则',
  'rule {rule}': '规则 {rule}',
  'the rules could not be read: {error}': '无法读取规则：{error}',
  '{name}: no rule names it, and it has not been probed yet. It is sorted the first time it is asked.':
      '{name}：没有匹配的规则，也还没有探测过。首次查询时会被分流。',
  'Saved. The rules are in effect.': '已保存。规则已生效。',
  'Names are not sorted': '域名未分流',
  'Every name goes the way its address goes. The names desk is off, or yamabiko runs as a local proxy, where there is none.':
      '每个域名都按其地址的去向走。域名分流已关闭，或者 yamabiko 以本地代理方式运行（该方式下没有域名分流）。',
  'Turn it on (takes a restart)': '开启（需重启）',
  'no contact': '无响应',
  'sorted at the DNS question': '在 DNS 查询时分流',
  'questions': '次查询',
  '{n} sorted by a probe': '其中 {n} 次由探测判定',
  '{n} IPv6 questions answered empty': '{n} 次 IPv6 查询返回空应答',
  'Probes': '探测',
  '{n} names went as their site · {checked} answers checked, {corrected} put right':
      '{n} 个域名随站点分流 · 复查应答 {checked} 次，纠正 {corrected} 次',
  '{n} names went as their site': '{n} 个域名随站点分流',
  'Routes made': '已建路由',
  '{out} out, {in} in, {failed} failed': '隧道外 {out}，隧道内 {in}，失败 {failed}',
  '{out} out, {in} in': '隧道外 {out}，隧道内 {in}',
  'Which way would a name go?': '查询域名的去向',
  'Ask': '查询',
  'Rules': '规则',
  'Sort names no rule names': '没有规则的域名也分流',
  'The most specific rule wins, in whatever order they stand: a name, then the longest suffix, then a keyword. A list is a file of names beside yamabiko.toml.':
      '不论排列顺序，最具体的规则优先：先是完整域名，然后是最长的后缀，最后是关键字。列表是放在 yamabiko.toml 旁边的域名文件。',
  'Keep what probes found across restarts, encrypted for this user alone. Turned off, what was kept is deleted.':
      '重启后保留探测结果（加密保存，仅当前用户可读）。关闭后，已保留的结果会被删除。',
  'Add a rule': '添加规则',
  'Save rules': '保存规则',
  'Remove': '删除',
  'Lately': '最近',
  '{n} names': '{n} 个域名',
  'No name asked yet.': '还没有查询。',
  'a route into the tunnel': '进隧道的路由',
  'a route out of the tunnel': '出隧道的路由',
  // The connections page.
  '{n} open': '{n} 个',
  '{shown} of {n} open': '{n} 个中的 {shown} 个',
  'Program or address': '程序或地址',
  'no attributable connections': '没有能确定所属程序的连接',
  'none of them has that in it': '没有匹配的连接',
  // The log page.
  '1 line': '1 行',
  '{n} lines': '{n} 行',
  '{shown} of {n} lines': '{n} 行中的 {shown} 行',
  'Find in the log': '在日志中查找',
  'Follow': '自动滚动',
  'Copy what is shown': '复制当前显示的行',
  'yamabiko does not answer': 'yamabiko 没有响应',
  'nothing logged yet': '还没有日志',
  'no line has that in it': '没有匹配的行',
  // The devices page.
  'Devices': '设备',
  'no SOCKS5 entry': '没有 SOCKS5 入口',
  'SOCKS5 entry at {address}': 'SOCKS5 入口：{address}',
  'Phones, televisions and other machines on this network can use the tunnel through this one, by its SOCKS5 entry. With no keys, any device on the network may. Once there is a key, every device but this machine has to give one.': '同一网络里的手机、电视等设备，可以通过本机的 SOCKS5 入口使用隧道。没有密钥时，网络里的任何设备都能用。只要建了一个密钥，除本机以外的所有设备都必须提供密钥。',
  'This yamabiko runs as a network adapter and has no SOCKS5 entry, so there is nothing for a device to connect to. A machine that shares its tunnel runs with socks-listen (for example 0.0.0.0:1080) in place of tun-addr.': '当前 yamabiko 以网络适配器方式运行，没有 SOCKS5 入口，其他设备无处可连。要共享隧道的机器，请用 socks-listen（例如 0.0.0.0:1080）代替 tun-addr 来运行。',
  'The entry listens at {address}, which only this machine reaches. For other devices, set socks-listen to an address the network reaches, for example 0.0.0.0:1080, and restart.': '入口监听在 {address}，只有本机能访问。要让其他设备使用，请把 socks-listen 设为网络可达的地址（例如 0.0.0.0:1080）并重新启动。',
  'A key for a device': '设备密钥',
  'phone, tv, laptop …': 'phone、tv、laptop …',
  'Make a key': '生成密钥',
  'A name is letters, digits, - and _: the device the key is for, such as phone or tv.':
      '名称只能用字母、数字、- 和 _，写上使用这个密钥的设备，例如 phone 或 tv。',
  'A key for {name} is made, and in effect.': '已为 {name} 生成密钥，并已生效。',
  'The first key closes the entry to every device that has none.':
      '生成第一个密钥后，没有密钥的设备都将无法使用入口。',
  'One key for each device: revoking it shuts out that device alone.':
      '每台设备一个密钥：吊销后只有那台设备不能再用。',
  'Keys': '密钥',
  '{n} devices': '{n} 台',
  'No keys yet.': '还没有密钥。',
  'Revoke': '吊销',
  'Revoke the key of {name}?': '吊销 {name} 的密钥？',
  'This is the last key. With no keys, any device on this network may use the entry without one.':
      '这是最后一个密钥。没有密钥后，本网络里的任何设备都能不带密钥使用入口。',
  'The device is shut out within seconds. The other keys stay as they are.':
      '这台设备会在几秒内无法使用。其他密钥不受影响。',
  'The key of {name} is revoked.': '已吊销 {name} 的密钥。',
  'There is no address to give this device yet: the entry is not one other devices reach, or this machine is on no private network now.':
      '还没有可以告诉这台设备的地址：入口不是其他设备能访问到的，或者本机当前不在任何私有网络里。',
  'QR code': '二维码',
  'no code': '无二维码',
  'Server': '服务器',
  'Port': '端口',
  'User name': '用户名',
  'Password': '密码',
  'Copy the link': '复制链接',
  'Copy the key': '复制密钥',
  'The link is copied.': '已复制链接。',
  'The key is copied.': '已复制密钥。',
  'Cover the key': '隐藏密钥',
  'Scan the code with the device, or type these into its proxy settings. The key is the password.':
      '用设备扫描二维码，或把这些填进设备的代理设置。密钥就是密码。',
  // The settings page.
  'Form': '表单',
  'Raw TOML': '直接编辑 TOML',
  'Subscription': '订阅',
  'Test': '测试',
  'Reload': '重新加载',
  'Save': '保存',
  'saved': '已保存',
  'load failed: {error}': '加载失败：{error}',
  'Retry loading config': '重新加载配置',
  'Address': '地址',
  'https://… a list of tsubasa:// nodes': 'https://…（tsubasa:// 节点列表）',
  '1 node from it, last fetched {when}': '来自它的节点 1 个，上次获取 {when}',
  '{n} nodes from it, last fetched {when}': '来自它的节点 {n} 个，上次获取 {when}',
  'never': '从未',
  'Fetching replaces the nodes this subscription gave before with the ones it gives now. Nodes added by hand stay.':
      '获取后，这个订阅以前给出的节点会被替换成现在给出的。手动添加的节点保持不变。',
  'Fetch': '获取',
  'Update': '更新',
  'fetching the subscription…': '正在获取订阅…',
  'fetched': '已获取',
  'the subscription could not be fetched: {error}': '无法获取订阅：{error}',
  'testing nodes…': '正在测试节点…',
  'no nodes configured': '没有配置节点',
  'node test failed: {error}': '节点测试失败：{error}',
  'Transport': '传输',
  'Paths': '路径数',
  'Obfuscation': '混淆',

  // The settings page, section by section.
  '{look} look': '{look} 外形',
  'obfuscated': '已混淆',
  'A server needs a name.': '服务器需要一个名称。',
  'The address is host:port, as in example.org:443.':
      '地址写成 主机:端口，例如 example.org:443。',
  'The look needs the name of the site to ask for.': '外形需要填写要请求的站点名称。',
  'The QUIC look goes over UDP.': 'QUIC 外形只能走 UDP。',
  'The TLS look goes under TCP headers.': 'TLS 外形只能走 TCP 头下。',
  '{what} takes a whole number.': '“{what}”要填整数。',
  'An exit needs a name and an address.': '出口需要名称和地址。',
  'A lane needs a name and a server.': '分线需要名称和服务器。',
  'Name the resolvers the adapter is to have, or choose the usual ones.':
      '请填写网卡要用的解析器，或选择“常用的”。',
  'The sizes dropped are two numbers, the smaller first.': '被丢弃的长度范围是两个数，小的在前。',
  'The loss to be left is a percentage, such as 0.1.': '允许剩余的丢包率是一个百分数，例如 0.1。',
  'Servers': '服务器',
  'Routing': '分流',
  'Adapter or proxy': '网卡或代理',
  'Wire': '传输',
  'Loss repair': '丢包修复',
  'Upkeep': '维护',
  'As it is: {list}': '当前使用：{list}',
  'yamabiko starts on this one': 'yamabiko 启动时用这个',
  'Start on this one': '启动时用这个',
  'Add servers by their links': '用链接添加服务器',
  'tsubasa://… one link to a line': 'tsubasa://…（每行一个链接）',
  'Each has its own address, password and way through. yamabiko starts on the one marked; the Service page moves between them.':
      '每个服务器有自己的地址、密码和传输方式。yamabiko 启动时用选中的那个；在“运行”页可以在它们之间切换。',
  'from the subscription': '来自订阅',
  'Edit': '编辑',
  'added when saved': '保存时添加',
  'Add a server': '添加服务器',
  'Add by link': '用链接添加',
  'Exits that share one password': '共用一个密码的出口',
  'With servers above, these are not used.': '上面有服务器时，这些出口不会被使用。',
  'The plain way: a name and an address each, with the password below and the transport of the Wire section.':
      '简单的写法：每个出口一个名称和一个地址，用下面的密码和“传输”分区里的传输方式。',
  'name': '名称',
  'Add an exit': '添加出口',
  'One is set. It is not shown; type another to change it.':
      '已设置，不会显示；要修改就输入新的。',
  'None is set. Exits need it, and a server whose link carries none.':
      '尚未设置。出口需要它，链接里不带密码的服务器也需要。',
  'unchanged': '不修改',
  'the pre-shared key': '预共享密钥',
  'What stays off the tunnel': '不走隧道的',
  'Home country': '所在国家',
  'The networks registered to it are kept off the tunnel, and names are sorted as for a client there.':
      '登记在该国的网段不走隧道，域名按该国客户端的视角分流。',
  'IPv6': 'IPv6',
  'Refused, applications fall back to IPv4 and nothing goes round the tunnel; left alone, IPv6 goes out as it would without yamabiko. Through the tunnel, the adapter needs an IPv6 address after its IPv4 one, in the network the server gives its clients, and what goes direct goes by IPv4.': '拒绝时，应用会退回 IPv4，不会有流量绕过隧道；放行时，IPv6 照没有 yamabiko 时那样直接出去。走隧道时，网卡地址里要在 IPv4 地址后面写上 IPv6 地址（在服务端分给客户端的网段里），直连的流量只走 IPv4。',
  'Refused while the tunnel is up': '隧道开启时拒绝',
  'Left to the network': '交给本地网络',
  'Through the tunnel': '走隧道',
  'Networks that go direct as well': '另外直连的网段',
  'Ranges to keep off the tunnel beside the list above: a home network, an office.':
      '除上面的列表外，还要不走隧道的网段：家里的网络、办公室。',
  'Rules about addresses': '地址规则',
  'A range, and where it goes. Rules about names are on the Names page.':
      '一个网段，以及它走哪里。域名规则在“域名”页。',
  'A lane is a name for a choice of server. A rule that ends in the name sends what it rules by that server; the rest goes by the one in use. Lanes need servers and the adapter.':
      '分线是给“选哪个服务器”起的名字。规则末尾写这个名字，它管的流量就走那个服务器；其余的走当前使用的服务器。分线需要服务器和网卡模式。',
  'a server': '选择服务器',
  'Add a lane': '添加分线',
  'Resolvers for the adapter': '网卡的解析器',
  'Where names are asked': '域名向谁查询',
  'The adapter is given resolvers so that names are asked through the tunnel and not at whichever resolver the network hands out.':
      '给网卡指定解析器，域名查询就经隧道发出，而不是发给本地网络分配的解析器。',
  'The usual ones': '常用的',
  'These': '指定的',
  'The system\'s, left as they are': '不动系统的设置',
  'Sorting names': '域名分流',
  'With the adapter, yamabiko reads the DNS questions and sends each name the way its rule says. The rules are on the Names page.':
      '网卡模式下，yamabiko 读取 DNS 查询，按规则决定每个域名走哪边。规则在“域名”页。',
  'Sort names': '按域名分流',
  'Off, names are not looked at: addresses alone decide what goes where.':
      '关闭后不看域名，只按地址决定走向。',
  'A probe through the tunnel asks what a client on a domestic network would be told, and the name goes direct where the answer is domestic.':
      '经隧道发一次探测，询问境内网络上的客户端会得到什么回答；回答是境内地址的域名就直连。',
  'Keep what probes found': '保留探测结果',
  'Across restarts, encrypted for this user alone. Turned off, what was kept is deleted.':
      '跨重启保留，只为当前用户加密保存。关闭后，已保留的会被删除。',
  'Who is asked': '向谁查询',
  'Resolvers for names that go direct': '直连域名用的解析器',
  'Asked outside the tunnel. An address, or an https:// address to ask over HTTPS.':
      '不经隧道查询。填地址；填 https:// 地址则用 HTTPS 查询。',
  'Resolvers for probes': '探测用的解析器',
  'Asked through the tunnel. They must honour the client-subnet option. An https:// address is asked over HTTPS, and is written with an address for its host.':
      '经隧道查询。它们必须支持客户端子网（ECS）选项。https:// 地址用 HTTPS 查询，主机要写成地址。',
  'The network a probe asks for': '探测时声称的网段',
  'A domestic network, /16 to /24: the probe asks what a client there would be told.':
      '一个境内网段，/16 到 /24：探测询问那里的客户端会得到什么回答。',
  'Lists': '名单',
  'Lists at an address are fetched again after': '按地址指定的名单多久重新下载',
  'A rule may name a list by its https address. A copy is kept, and fetched again once it is this old. 0 fetches a list once and keeps it.':
      '规则里的名单可以写 https 地址。程序保留一份副本，副本超过这个时间就重新下载。填 0 则只下载一次，之后一直用它。',
  'Answers kept past their time': '过期回答继续使用的时间',
  'An answer through the tunnel is given again this long after it ran out, while a new one is fetched. 0 keeps none.':
      '经隧道得到的回答过期后，在这段时间内仍会继续给出，同时去取新的。填 0 则不保留。',
  'How this machine uses the tunnel': '这台机器怎么用隧道',
  'Mode': '模式',
  'A SOCKS5 and HTTP proxy: what is pointed at it goes through the tunnel, the rest does not. No administrator rights.':
      '一个 SOCKS5 和 HTTP 代理：指向它的流量走隧道，其余不走。不需要管理员权限。',
  'A network adapter: everything on this machine goes through the tunnel but what the routing keeps direct. Needs administrator rights.':
      '一块虚拟网卡：这台机器上除分流规则留作直连的以外，全部走隧道。需要管理员权限。',
  'Adapter': '网卡',
  'The proxy': '代理设置',
  'Listens at': '监听地址',
  '127.0.0.1 serves this machine alone. 0.0.0.0 serves the devices on its private networks too: the Devices page gives each a key.':
      '127.0.0.1 只供本机使用。0.0.0.0 还供本机所在私有网络上的设备使用：在“设备”页给每台设备发密钥。',
  'Networks served beside the private ones': '私有网络之外也提供服务的网段',
  'Beyond the private networks a key is always asked.': '私有网络之外一律要求密钥。',
  'Devices that need no key': '不需要密钥的设备',
  'For what cannot give one: a television, a console.': '给没法提供密钥的设备：电视、游戏机。',
  'The adapter': '网卡设置',
  'This machine\'s address inside the tunnel, with its network. Each client of an exit has its own. With IPv6 through the tunnel, its IPv6 address follows after a comma: 10.9.0.2/24,fd09::2/64.': '这台机器在隧道内的地址和网段。同一个出口的每个客户端各用各的。IPv6 走隧道时，在逗号后面写 IPv6 地址：10.9.0.2/24,fd09::2/64。',
  'Name': '名称',
  'What the system calls the adapter.': '系统里这块网卡的名字。',
  'Largest packet': '最大包长',
  'The adapter\'s MTU: what an application\'s packet may measure before the tunnel wraps it.':
      '网卡的 MTU：应用的包在被隧道封装之前最大能有多长。',
  'Gateway for the devices at home': '给家里的设备当网关',
  'On Linux. A device that takes this machine as its gateway is carried as this machine\'s own traffic is.':
      '仅 Linux。把这台机器设为网关的设备，其流量和本机自己的流量一样处理。',
  'Carry the devices that route through this machine': '承载经本机转发的设备',
  'Set the device\'s gateway and DNS server to this machine\'s address, by hand or in the router.':
      '把设备的网关和 DNS 服务器设成本机地址，手动设置或在路由器里设置。',
  'Their networks': '这些设备所在的网段',
  'Left empty: the private networks this machine is on.': '留空：本机所在的私有网络。',
  'Streams': '流',
  'For an exit that takes streams. Others are served as packets whatever is set here.':
      '用于支持流的出口。其他出口不管这里怎么设，都按包传输。',
  'TCP as streams': 'TCP 走流',
  'A TCP connection ends here and the exit opens its own, the long way carried by the stream layer. Off, it goes as packets through the tunnel.':
      'TCP 连接在本机终结，由出口另开一条，中间的长途由流层承载。关闭后按包走隧道。',
  'UDP as datagrams on streams': 'UDP 走流上的数据报',
  'Sent once, where the tunnel\'s repair would recover a lost packet: off unless the exit needs it.':
      '只发一次，丢了不会像隧道那样修复：除非出口需要，否则关闭。',
  'Transport and disguise': '传输与伪装',
  'For the exits that share one password. A server has its own, set where the server is.':
      '用于共用密码的出口。服务器各有各的，在服务器那里设置。',
  'UDP unless the path does not pass it.': '除非线路不放行 UDP，否则用 UDP。',
  'Fake-TCP': 'fake-TCP',
  'UDP, then fake-TCP if it stops': '先 UDP，不通了改 fake-TCP',
  'Every datagram keyed by the password, with no fixed bytes. Set on both ends; a public server needs it or a look.':
      '每个数据报都用密码加密变形，没有固定字节。两端都要开；公网服务器需要开它或使用外形。',
  'Each datagram begins': '每个数据报的开头',
  'As a TLS record does, or with nothing fixed.': '像 TLS 记录那样，或者没有固定内容。',
  'With nothing fixed': '没有固定内容',
  'As a TLS record': '像 TLS 记录',
  'Look': '外形',
  'None': '无',
  'The site the look asks for': '外形请求的站点',
  'The name the server was given for its look.': '服务器配置外形时用的站点名。',
  'Paths and sessions': '路径与会话',
  'Sockets to the server, each with its own source port. Routers send different ports over different links, which lose differently: the ones that lose least are used. UDP only.':
      '连到服务器的套接字数，每个用不同的源端口。路由器会把不同端口送上不同的链路，丢包情况各不相同：用丢得最少的那些。仅 UDP。',
  'A new session about every': '每隔大约这么久换一个新会话',
  'From fresh source ports, with a handshake of its own; connections go on across it. Empty: never.':
      '换新的源端口、重新握手；已有连接不受影响。留空：不换。',
  'Keepalive every': '保活间隔',
  'What an idle session sends so that the path keeps it.': '空闲会话为了不被线路丢弃而发送的包。',
  'What may go on the wire at most.': '线路上允许发送的最大长度。',
  'Sizes the path drops': '线路丢弃的长度',
  'Sizes to keep out of': '要避开的长度',
  'Some paths drop datagrams of certain sizes. Found: yamabiko measures which and sends around them.':
      '有些线路会丢弃特定长度的数据报。“自动测出”：由 yamabiko 测出是哪些长度并避开。',
  'Found': '自动测出',
  'A datagram of a dropped size': '遇到会被丢弃的长度时',
  'Padded past the sizes, or split under them.': '填充到比它长，或者拆分到比它短。',
  'Whichever costs less': '哪种代价小用哪种',
  'Is padded': '填充',
  'Is split': '拆分',
  'Keep measuring': '持续测量',
  'The sizes dropped are found at the start and followed as they change.':
      '启动时测出被丢弃的长度，之后随变化跟踪。',
  'Find the largest size that passes whole': '找出不分片能通过的最大长度',
  'So that nothing is fragmented on the way.': '这样途中不会被分片。',
  'Put packets back in order': '把包重新排好顺序',
  'A path that reorders makes the TCP inside resend for nothing. Packets in order are not held.':
      '乱序的线路会让隧道内的 TCP 白白重传。本来就按序的包不会被扣留。',
  'Repair packets': '修复包',
  'Lost packets are rebuilt from repair packets sent beside them, with no wait for a resend. Set on both ends.':
      '丢失的包用随同发送的修复包重建，不用等重传。两端都要设置。',
  'Send repair packets': '发送修复包',
  'As many as the loss measured calls for.': '数量按测得的丢包率决定。',
  'Packets to a group': '每组的包数',
  'Repairs are made over groups of this many.': '修复包按这么多个包为一组生成。',
  'Repairs to a group at least': '每组至少的修复包数',
  'Sent even while nothing is lost. 0 leaves a clean path without them.':
      '没有丢包时也发送。填 0 则干净的线路上不发。',
  'Loss to be left after repair': '修复后允许剩余的丢包率',
  'What this end may still lose: repairs are added until the loss measured comes under it. Empty: the program\'s own figure.':
      '本端最终还能容忍的丢包：修复包会一直加到测得的丢包低于它。留空：用程序自己的值。',
  'Ask again for what repair could not rebuild': '修复不了的再向对端要',
  'The other end sends fresh repairs for a group that is still short.':
      '对端会为仍然缺包的组补发新的修复包。',
  'Pacing': '发送节奏',
  'Experimental. Set on both ends.': '实验性功能。两端都要设置。',
  'Pace by delay': '按延迟控制速率',
  'The rate follows the delay the path adds and not its loss.':
      '速率跟随线路增加的延迟，而不是丢包。',
  'Hold a share against flows that fill buffers': '面对填满缓冲区的流时守住份额',
  'Where others on the path send until it drops.': '用于线路上有其他流一直发到丢包的情况。',
  'This panel and other tools': '面板和其他工具',
  'Control address': '控制地址',
  'Where yamabiko answers this panel and other tools. The panel asks at {address}: at another it no longer finds yamabiko.':
      'yamabiko 在这里应答面板和其他工具。面板固定连 {address}：改成别的地址，面板就找不到 yamabiko 了。',
  'Metrics address': '指标地址',
  'Figures for Prometheus at /metrics. Empty: none.':
      '在 /metrics 提供给 Prometheus 的指标。留空：不提供。',
  'Say more in the log': '日志写得更详细',
  'Every decision, for finding a fault.': '记录每一个决定，用于排查问题。',
  'On a timer': '定时执行',
  'Tune repair and pacing again every': '每隔这么久重新调整修复和节奏参数',
  'Their settings are tried one after another on the path as it is and the best is kept, again this often. Empty: never.':
      '在当前线路上把各组参数逐一试一遍，留下最好的，并按这个间隔重做。留空：不做。',
  'Write the path\'s figures to the log every': '每隔这么久把线路数据写进日志',
  'Loss, delay and what repair did, as a summary. Empty: never.':
      '丢包、延迟和修复效果的汇总。留空：不写。',
  'seconds': '秒',
  'minutes': '分钟',
  'hours': '小时',
  'Another server has that name.': '已有同名的服务器。',
  'Hide': '隐藏',
  'what to call it': '给它起个名字',
  'Empty: the password the exits share.': '留空：使用出口共用的密码。',
  'Disguise': '伪装',
  'Done': '完成',

  // The settings page, section by section.
  'As a proxy yamabiko does not go by servers yet: it goes by the exits below. Servers are for the adapter.':
      '代理模式下 yamabiko 还不能使用服务器：它用下面的出口。服务器用于网卡模式。',
  'As a proxy yamabiko does not go by servers yet: it needs an exit that shares the password, and the servers have to be taken out before this is saved.':
      '代理模式下 yamabiko 还不能使用服务器：需要一个共用密码的出口，保存之前要先把服务器移除。',
  'Further ways (also) go over UDP to the server itself, not beside a relay chain.':
      '备用地址（also）经 UDP 直达出口本身，不能与中继链同用。',
  'A session opens as a browser\'s handshake to a site, in the obfuscation\'s place: QUIC over UDP, TLS under TCP headers.':
      '会话以浏览器对某站点的握手开场，代替混淆：UDP 上是 QUIC，TCP 头下是 TLS。',
  'Further ways (also)': '备用地址 (also)',
  'Other addresses of the same server, by commas: a bare address takes its ports, an address with a port is that way only.':
      '同一出口的其它地址，逗号分隔：裸地址跟出口同端口段，带端口的只走那个端口。',
};
