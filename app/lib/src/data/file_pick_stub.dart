import 'package:file_picker/file_picker.dart';

import 'file_pick.dart';

Future<PickedUploadFile?> pickUploadFile() async {
  try {
    final result = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: uploadAllowedExtensions,
    );
    if (result == null) return null;
    return PickedUploadFile(name: result.name, readAsBytes: result.readAsBytes);
  } catch (_) {
    throw StateError(
      'Não foi possível abrir o seletor de arquivos. Tente novamente.',
    );
  }
}
