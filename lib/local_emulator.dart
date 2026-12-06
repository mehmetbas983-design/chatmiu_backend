import 'package:flutter/foundation.dart';

String get localEmulatorHost =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? '10.0.2.2'
        : '127.0.0.1';
