import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:amplify_storage_s3/amplify_storage_s3.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:cleer_api/src/services/amplify_providers.dart';
import 'package:cleer_api/src/services/storage/models/upload_file/upload_file_request.dart';

part 'amplify_storage_service_client.g.dart';

@Riverpod(keepAlive: true)
AmplifyStorageServiceClient amplifyStorageServiceClient(Ref ref) =>
    AmplifyStorageServiceClient(
      amplifyStorage: ref.watch(amplifyStorageProvider),
    );

class AmplifyStorageServiceClient {
  final StorageCategory _amplifyStorage;

  AmplifyStorageServiceClient({required StorageCategory amplifyStorage})
    : _amplifyStorage = amplifyStorage;

  Future<String> uploadFile(UploadFileRequest request) async {
    final uploadOperation = _amplifyStorage.uploadFile(
      // A browser has no file path (an XFile there is a blob URL), so web uploads must send the bytes. KYC always does,
      // as before; the phone app reads other files from disk, which avoids loading large videos into memory.
      localFile: kIsWeb || request.path.startsWith('kyc/')
          ? AWSFile.fromData(await request.file.readAsBytes(), name: request.file.name, contentType: request.file.mimeType)
          : AWSFile.fromPath(request.file.path),
      path: StoragePath.fromString(request.path),
      onProgress: (progress) =>
          request.onProgress?.call(progress.fractionCompleted),
    );
    final result = await uploadOperation.result;
    return result.uploadedItem.path;
  }

  Future<Uri> getUrl(String path) async {
    final result = await _amplifyStorage
        .getUrl(
          path: StoragePath.fromString(path),
          options: StorageGetUrlOptions(
            pluginOptions: S3GetUrlPluginOptions(
              // The link dies with the sign-in that made it (about an hour), so asking for longer means nothing.
              expiresIn: Duration(hours: 1),
              // No extra request per picture to ask "does it exist?": a missing picture simply fails to load, and the
              // screen shows its placeholder either way.
              validateObjectExistence: false,
            ),
          ),
        )
        .result;
    return result.url;
  }

  Future<StorageRemoveResult<StorageItem>> removeFile(String path) async {
    final result = await _amplifyStorage
        .remove(path: StoragePath.fromString(path))
        .result;
    return result;
  }

  // Future<StorageRemoveManyResult<StorageItem, Object>> removeManyFiles(
  //   List<String> paths,
  // ) async {
  //   final result = await _amplifyStorage
  //       .removeMany(
  //         paths: paths.map((path) => StoragePath.fromString(path)).toList(),
  //       )
  //       .result;
  //   return result;
  // }
}
