import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// The browser's own contact picker (the Contact Picker API). The person chooses one contact in the browser's sheet
/// and only that contact's name and number reach the page; the site never sees the contact list. Today this exists
/// in Chrome on Android. Safari on iPhone does not offer contacts to websites, so there the button is not shown.
JSObject? get _manager {
  final navigator = globalContext.getProperty<JSObject?>('navigator'.toJS);
  if (navigator == null || !navigator.has('contacts') || !globalContext.has('ContactsManager')) return null;
  return navigator.getProperty<JSObject?>('contacts'.toJS);
}

bool get browserContactPickerAvailable => _manager != null;

Future<({String name, String? number})?> pickBrowserContact() async {
  final manager = _manager;
  if (manager == null) return null;
  final wanted = <JSAny?>['name'.toJS, 'tel'.toJS].toJS;
  final options = JSObject()..setProperty('multiple'.toJS, false.toJS);
  final picked = (await manager.callMethod<JSPromise<JSArray<JSObject>>>('select'.toJS, wanted, options).toDart).toDart;
  if (picked.isEmpty) return null;
  String? first(String key) {
    final values = picked.first.getProperty<JSArray<JSString>?>(key.toJS)?.toDart;
    return values == null || values.isEmpty ? null : values.first.toDart;
  }

  return (name: (first('name') ?? '').trim(), number: first('tel'));
}
