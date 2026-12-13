/// State models for the scriptable surface: custom windows and dialogs.
///
/// These are plain data, owned by the host, so the interpreter stays sandboxed
/// (it only ever asks the host to mutate them) and the UI can render them.
library;

enum MslWindowKind { listbox, editbox }

/// One line in a custom window. mSL's control codes are stripped before the
/// line reaches the model; the raw text is kept for `$window().lbtext`.
class MslWindowLine {
  MslWindowLine(this.text, {this.time});

  final String text;
  final DateTime? time;
}

/// A `/window` created by a script: `-l` listbox (default) or `-e` editbox.
class MslScriptWindow {
  MslScriptWindow({
    required this.name,
    this.kind = MslWindowKind.listbox,
    this.title = '',
    this.hidden = false,
    this.minimized = false,
    this.associated,
    this.x = 80,
    this.y = 80,
    this.w = 460,
    this.h = 320,
    this.scriptId = '',
    this.scriptName = 'script',
  });

  final String name;
  MslWindowKind kind;
  String title;
  bool hidden;
  bool minimized;

  /// `-k<nick>` associates a window with a nick (query-style); `-o`-style
  /// "as a channel" has no analogue and is ignored.
  String? associated;

  int x;
  int y;
  int w;
  int h;

  final String scriptId;
  final String scriptName;

  final List<MslWindowLine> lines = <MslWindowLine>[];
  String editText = '';
  int selected = -1;

  bool get isListbox => kind == MslWindowKind.listbox;
  bool get isEditbox => kind == MslWindowKind.editbox;
  int get lineCount => lines.length;

  String lineAt(int index) {
    if (index < 0 || index >= lines.length) return '';
    return lines[index].text;
  }

  void add(String text, {int? at}) {
    final line = MslWindowLine(text, time: DateTime.now());
    if (at == null || at < 0 || at > lines.length) {
      lines.add(line);
    } else {
      lines.insert(at, line);
    }
  }

  bool replace(int index, String text) {
    if (index < 0 || index >= lines.length) return false;
    lines[index] = MslWindowLine(text, time: lines[index].time);
    return true;
  }

  bool delete(int index) {
    if (index < 0 || index >= lines.length) return false;
    lines.removeAt(index);
    if (selected >= lines.length) selected = lines.length - 1;
    return true;
  }

  void clear() {
    lines.clear();
    selected = -1;
  }

  String get selectedText => lineAt(selected);
}

/// Control kinds a `dialog` block can declare. Anything else is parsed as
/// unsupported and reported in `docs/msl-compatibility.md`.
enum MslControlKind {
  text,
  edit,
  editMultiline,
  button,
  check,
  radio,
  list,
  combo,
  box,
  tab,
  icon,
  link,
  progress,
  scroll,
}

MslControlKind? mslControlKind(String name) {
  switch (name.toLowerCase()) {
    case 'text':
    case 'label':
      return MslControlKind.text;
    case 'edit':
      return MslControlKind.edit;
    case 'editbox':
    case 'multiedit':
      return MslControlKind.editMultiline;
    case 'button':
      return MslControlKind.button;
    case 'check':
      return MslControlKind.check;
    case 'radio':
      return MslControlKind.radio;
    case 'list':
      return MslControlKind.list;
    case 'combo':
      return MslControlKind.combo;
    case 'box':
      return MslControlKind.box;
    case 'tab':
      return MslControlKind.tab;
    case 'icon':
      return MslControlKind.icon;
    case 'link':
      return MslControlKind.link;
    case 'progress':
      return MslControlKind.progress;
    case 'scroll':
      return MslControlKind.scroll;
    default:
      return null;
  }
}

class MslDialogControl {
  MslDialogControl({
    required this.id,
    required this.kind,
    this.text = '',
    this.x = 0,
    this.y = 0,
    this.w = 40,
    this.h = 14,
    this.styles = '',
    this.value = '',
    this.checked = false,
    this.selected = -1,
    this.items = const <String>[],
  });

  final int id;
  final MslControlKind kind;
  String text;
  int x;
  int y;
  int w;
  int h;

  /// The raw style list from the block (`ok`, `cancel`, `multi`, `drop`, …).
  final String styles;

  /// Current contents for edits and lists; `text` is the caption.
  String value;
  bool checked;
  int selected;
  bool disabled = false;
  List<String> items;

  bool get isButtonish =>
      kind == MslControlKind.button || kind == MslControlKind.check || kind == MslControlKind.radio;

  bool get holdsText =>
      kind == MslControlKind.edit ||
      kind == MslControlKind.editMultiline ||
      kind == MslControlKind.combo ||
      kind == MslControlKind.text;

  bool get isList => kind == MslControlKind.list || kind == MslControlKind.combo;
}

/// A `dialog` block: the layout a script declares, and the table `/dialog -l`
/// loads it into.
class MslDialogLayout {
  MslDialogLayout({
    required this.name,
    this.title = '',
    this.width = 240,
    this.height = 120,
    this.scriptId = '',
    this.scriptName = 'script',
    this.issue,
  });

  /// Table name used by `/dialog` and `$dialog()`.
  final String name;
  String title;
  int width;
  int height;
  final String scriptId;
  final String scriptName;

  /// Set when the block was malformed; the dialog still loads with what parsed.
  final String? issue;

  final List<MslDialogControl> controls = <MslDialogControl>[];

  MslDialogControl? control(int id) {
    for (final control in controls) {
      if (control.id == id) return control;
    }
    return null;
  }

  MslDialogControl? controlByName(String label) {
    final wanted = label.toLowerCase();
    for (final control in controls) {
      if (control.text.toLowerCase() == wanted) return control;
    }
    return null;
  }

  MslDialogLayout copyFor(String asName) {
    final copy = MslDialogLayout(
      name: asName,
      title: title,
      width: width,
      height: height,
      scriptId: scriptId,
      scriptName: scriptName,
      issue: issue,
    );
    for (final control in controls) {
      copy.controls.add(MslDialogControl(
        id: control.id,
        kind: control.kind,
        text: control.text,
        x: control.x,
        y: control.y,
        w: control.w,
        h: control.h,
        styles: control.styles,
        value: control.value,
        checked: control.checked,
        selected: control.selected,
        items: List<String>.of(control.items),
      ));
    }
    return copy;
  }
}

/// A layout that has been shown: what `/did`, `$did` and the DIALOG events
/// read and write while it is on screen.
class MslDialogInstance {
  MslDialogInstance({
    required this.layout,
    required this.modal,
    this.openedAt,
  });

  final MslDialogLayout layout;
  final bool modal;
  final DateTime? openedAt;

  String get name => layout.name;
  List<MslDialogControl> get controls => layout.controls;

  MslDialogControl? control(int id) => layout.control(id);

  /// The id mSL reports for the control that most recently raised an event.
  int activeId = 0;

  bool get isEdit => activeId != 0 &&
      (control(activeId)?.kind == MslControlKind.edit ||
          control(activeId)?.kind == MslControlKind.editMultiline ||
          control(activeId)?.kind == MslControlKind.combo);

  String get activeText => control(activeId)?.value ?? '';
}

/// The standard mSL dialog button sets, as `/dialog` and `did -a` expect them.
/// Frek renders these as the dialog's action row instead of laying them out by
/// hand, so scripts that use them get a native-looking footer.
const Map<String, List<String>> kMslStandardButtons = <String, List<String>>{
  r'$ok': <String>['&OK'],
  r'$cancel': <String>['&Cancel'],
  r'$close': <String>['&Close'],
  r'$okcancel': <String>['&OK', '&Cancel'],
  r'$yesno': <String>['&Yes', '&No'],
  r'$yesnocancel': <String>['&Yes', '&No', '&Cancel'],
  r'$retrycancel': <String>['&Retry', '&Cancel'],
  r'$abortretryignore': <String>['&Abort', '&Retry', '&Ignore'],
};
