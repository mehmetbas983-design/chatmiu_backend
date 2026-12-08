import 'package:flutter/foundation.dart';

String get localEmulatorHost =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? '192.168.1.103'
        : '127.0.0.1';
