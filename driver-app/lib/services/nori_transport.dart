export 'nori_transport_stub.dart'
    if (dart.library.io) 'nori_transport_io.dart'
    if (dart.library.js_interop) 'nori_transport_web.dart';
