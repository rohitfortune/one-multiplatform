import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;
import 'dart:js_interop';

void cleanWebUrl() {
  try {
    final location = web.window.location;
    final origin = location.origin;
    final pathname = location.pathname;
    
    // If we're using hash routing, the query params might be appended to the hash.
    // e.g. http://localhost:5000/#/dashboard?code=xyz
    final hash = location.hash;
    
    String newUrl = origin + pathname;
    if (hash.isNotEmpty) {
      // Keep only the route part of the hash, discard the query string
      final hashRoute = hash.split('?').first;
      newUrl += hashRoute;
    }
    
    web.window.history.replaceState(null.jsify(), '', newUrl);
  } catch (e) {
    debugPrint("Could not clean URL: $e");
  }
}
