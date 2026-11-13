import 'dart:js_interop';

import 'package:web/web.dart' as web;

Future<bool> downloadBackupFile(String json) async {
  final blob = web.Blob(
    [json.toJS].toJS,
    web.BlobPropertyBag(type: 'application/json;charset=utf-8'),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download =
        'pregai-backup-${DateTime.now().toUtc().millisecondsSinceEpoch}.json'
    ..style.display = 'none';
  try {
    web.window.document.body?.append(anchor);
    anchor.click();
    return true;
  } finally {
    anchor.remove();
    web.URL.revokeObjectURL(url);
  }
}
