import 'dart:io';

abstract class ImagePipeline {
  Future<void> process(String inputPath, String outputPath);
}

class IdentityImagePipeline implements ImagePipeline {
  const IdentityImagePipeline();

  @override
  Future<void> process(String inputPath, String outputPath) async {
    if (inputPath == outputPath) return;
    final destination = File(outputPath);
    await destination.parent.create(recursive: true);
    await File(inputPath).copy(outputPath);
  }
}
