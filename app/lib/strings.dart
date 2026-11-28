import 'package:material_ui/material_ui.dart';

/// App texts in English and Spanish. Small on purpose: one table, no
/// code generation.
class S {
  static final ValueNotifier<String> lang = ValueNotifier('es');

  static const _t = <String, Map<String, String>>{
    'title': {'en': 'Pixel Fox Mapper', 'es': 'Pixel Fox Mapper'},
    'sign': {'en': 'Sign', 'es': 'Letrero'},
    'address': {'en': 'WLED address', 'es': 'Dirección WLED'},
    'addressHint': {
      'en': 'ESP32 hotspot: 4.3.2.1',
      'es': 'Punto de acceso ESP32: 4.3.2.1'
    },
    'connect': {'en': 'Connect', 'es': 'Conectar'},
    'connected': {'en': 'Connected', 'es': 'Conectado'},
    'notConnected': {
      'en': 'Join the sign Wi-Fi (WLED-AP), turn off mobile data, then connect.',
      'es': 'Conéctate al Wi-Fi del letrero (WLED-AP), apaga los datos móviles y pulsa Conectar.'
    },
    'ledCount': {'en': 'Number of LEDs', 'es': 'Número de LEDs'},
    'photos': {'en': 'photos', 'es': 'fotos'},
    'scan': {'en': 'Scan with camera', 'es': 'Escanear con la cámara'},
    'demo': {'en': 'Try with demo fox', 'es': 'Probar con el zorro demo'},
    'demoHard': {
      'en': 'Hard mode (bright room, glass)',
      'es': 'Modo difícil (luz, vidrio)'
    },
    'scanTip': {
      'en': 'Put the phone on a stand. Frame the whole sign. Don\'t move until it ends.',
      'es': 'Pon el teléfono en un soporte. Encuadra todo el letrero. No lo muevas hasta el final.'
    },
    'start': {'en': 'Start scan', 'es': 'Iniciar escaneo'},
    'locking': {'en': 'Locking camera…', 'es': 'Fijando la cámara…'},
    'photo': {'en': 'Photo', 'es': 'Foto'},
    'of': {'en': 'of', 'es': 'de'},
    'decoding': {'en': 'Finding LEDs…', 'es': 'Buscando LEDs…'},
    'result': {'en': 'Map', 'es': 'Mapa'},
    'found': {'en': 'found', 'es': 'encontrados'},
    'missing': {'en': 'Not found', 'es': 'No encontrados'},
    'none': {'en': 'none', 'es': 'ninguno'},
    'grid': {'en': 'WLED grid', 'es': 'Cuadrícula WLED'},
    'rotate': {'en': 'Rotate', 'es': 'Girar'},
    'mirror': {'en': 'Mirror', 'es': 'Espejo'},
    'send': {'en': 'Send map to sign', 'es': 'Enviar mapa al letrero'},
    'sent': {
      'en': 'Map saved. The sign is restarting.',
      'es': 'Mapa guardado. El letrero se está reiniciando.'
    },
    'copy': {'en': 'Copy ledmap.json', 'es': 'Copiar ledmap.json'},
    'copied': {'en': 'Copied', 'es': 'Copiado'},
    'again': {'en': 'Scan again', 'es': 'Escanear de nuevo'},
    'error': {'en': 'Something went wrong', 'es': 'Algo salió mal'},
    'effects': {'en': 'Effects', 'es': 'Efectos'},
    'openEffects': {'en': 'Choose effects', 'es': 'Elegir efectos'},
    'loadingFx': {'en': 'Loading effects from WLED…', 'es': 'Cargando efectos de WLED…'},
    'retry': {'en': 'Try again', 'es': 'Reintentar'},
    'search': {'en': 'Search effect', 'es': 'Buscar efecto'},
    'pickFx': {'en': 'Tap an effect', 'es': 'Toca un efecto'},
    'brightness': {'en': 'Brightness', 'es': 'Brillo'},
    'speed': {'en': 'Speed', 'es': 'Velocidad'},
    'intensity': {'en': 'Intensity', 'es': 'Intensidad'},
    'palette': {'en': 'Palette', 'es': 'Paleta'},
    'noCamera': {
      'en': 'Camera scan works on the phone app. Use the demo here.',
      'es': 'El escaneo con cámara funciona en el teléfono. Aquí usa el demo.'
    },
  };

  static String of(String key) => _t[key]?[lang.value] ?? _t[key]?['en'] ?? key;
}

/// Rebuilds a screen when the language changes.
mixin LangAware<T extends StatefulWidget> on State<T> {
  void _onLang() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    S.lang.addListener(_onLang);
  }

  @override
  void dispose() {
    S.lang.removeListener(_onLang);
    super.dispose();
  }
}
