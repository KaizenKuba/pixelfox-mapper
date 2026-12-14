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
    'openEffects': {'en': 'Effects (PF + WLED, on the sign)', 'es': 'Efectos (PF + WLED, en el letrero)'},
    'pfEffects': {'en': 'Pixel Fox effects', 'es': 'Efectos Pixel Fox'},
    'pfDemo': {'en': 'Pixel Fox effects on the demo fox', 'es': 'Efectos Pixel Fox en el zorro demo'},
    'fx_show': {'en': 'Auto show', 'es': 'Show automático'},
    'fx_show_d': {
      'en': 'Plays all effects one after another with soft fades.',
      'es': 'Pasa por todos los efectos, uno tras otro, con fundidos suaves.'
    },
    'fx_sweep': {'en': 'Sweep', 'es': 'Barrido'},
    'fx_sweep_d': {
      'en': 'A band of light crosses the sign and slowly turns.',
      'es': 'Una franja de luz cruza el letrero y va girando.'
    },
    'fx_fire': {'en': 'Fire', 'es': 'Fuego'},
    'fx_fire_d': {
      'en': 'Flames rise from the bottom of the real shape.',
      'es': 'Llamas que suben desde abajo, sobre la forma real.'
    },
    'fx_chase': {'en': 'Shape chase', 'es': 'Formas en cadena'},
    'fx_chase_d': {
      'en': 'Each letter and each part of the fox lights up in turn.',
      'es': 'Cada letra y cada parte del zorro se encienden por turno.'
    },
    'fx_ripple': {'en': 'Ripples', 'es': 'Ondas'},
    'fx_ripple_d': {
      'en': 'Rings of colour spread out from different parts.',
      'es': 'Anillos de color que salen desde distintas partes.'
    },
    'live': {'en': 'Live on the sign', 'es': 'En vivo en el letrero'},
    'liveHint': {
      'en': 'The phone sends every frame to the sign. Keep this screen open.',
      'es': 'El teléfono envía cada imagen al letrero. Deja esta pantalla abierta.'
    },
    'previewOnly': {
      'en': 'Preview only (no sign connected).',
      'es': 'Solo vista previa (no hay letrero conectado).'
    },
    'parts': {'en': 'parts', 'es': 'partes'},
    'loadingMap': {'en': 'Reading the map from the sign…', 'es': 'Leyendo el mapa del letrero…'},
    'noMap': {
      'en': 'No ledmap.json on the sign yet. Scan and send a map first.',
      'es': 'El letrero aún no tiene ledmap.json. Primero escanea y envía un mapa.'
    },
    'loadingFx': {'en': 'Loading effects from WLED…', 'es': 'Cargando efectos de WLED…'},
    'retry': {'en': 'Try again', 'es': 'Reintentar'},
    'search': {'en': 'Search effect', 'es': 'Buscar efecto'},
    'pickFx': {'en': 'Tap an effect', 'es': 'Toca un efecto'},
    'brightness': {'en': 'Brightness', 'es': 'Brillo'},
    'speed': {'en': 'Speed', 'es': 'Velocidad'},
    'intensity': {'en': 'Intensity', 'es': 'Intensidad'},
    'palette': {'en': 'Palette', 'es': 'Paleta'},
    'wipe': {'en': 'Delete map from sign', 'es': 'Borrar mapa del letrero'},
    'wipeTitle': {'en': 'Start from zero?', 'es': '¿Empezar desde cero?'},
    'wipeText': {
      'en': 'This deletes the scanned map (ledmap.json) and the 2D grid on the ESP32. WLED and your other settings stay. The sign restarts. Then scan again.',
      'es': 'Esto borra el mapa escaneado (ledmap.json) y la cuadrícula 2D del ESP32. WLED y tus otros ajustes se quedan. El letrero se reinicia. Luego escanea de nuevo.'
    },
    'wiped': {
      'en': 'Map deleted. The sign is restarting (wait 10 s, then Connect).',
      'es': 'Mapa borrado. El letrero se reinicia (espera 10 s y pulsa Conectar).'
    },
    'cancel': {'en': 'Cancel', 'es': 'Cancelar'},
    'show': {'en': 'Show editor (timeline)', 'es': 'Editor de show (línea de tiempo)'},
    'showTitle': {'en': 'Show', 'es': 'Show'},
    'showName': {'en': 'Show name', 'es': 'Nombre del show'},
    'showHint': {
      'en': 'Steps play one after another and loop. Saved on the board: it plays on its own, also after a power cut.',
      'es': 'Los pasos se reproducen uno tras otro y se repiten. Se guarda en la placa: suena sola, también después de un corte de luz.'
    },
    'addStep': {'en': 'Add step', 'es': 'Agregar paso'},
    'editStep': {'en': 'Step', 'es': 'Paso'},
    'seconds': {'en': 'Time', 'es': 'Tiempo'},
    'fade': {'en': 'Fade in', 'es': 'Fundido'},
    'color': {'en': 'Colour', 'es': 'Color'},
    'effect': {'en': 'Effect', 'es': 'Efecto'},
    'tryStep': {'en': 'Try on the sign', 'es': 'Probar en el letrero'},
    'duplicate': {'en': 'Duplicate', 'es': 'Duplicar'},
    'delete': {'en': 'Delete', 'es': 'Borrar'},
    'done': {'en': 'Done', 'es': 'Listo'},
    'saveShow': {'en': 'Save to sign and play', 'es': 'Guardar en el letrero y reproducir'},
    'saving': {'en': 'Saving…', 'es': 'Guardando…'},
    'saved': {
      'en': 'Show saved. The sign plays it now and at every power on.',
      'es': 'Show guardado. El letrero lo reproduce ahora y cada vez que se enciende.'
    },
    'atBoot': {'en': 'Start at power on', 'es': 'Iniciar al encender'},
    'total': {'en': 'Total', 'es': 'Total'},
    'emptyShow': {'en': 'No steps yet. Tap "Add step".', 'es': 'Aún no hay pasos. Toca "Agregar paso".'},
    'tooMany': {'en': 'Maximum 40 steps.', 'es': 'Máximo 40 pasos.'},
    'templates': {'en': 'Ready-made shows', 'es': 'Shows listos'},
    'tplPatrias': {'en': 'Fiestas Patrias (Chile)', 'es': 'Fiestas Patrias'},
    'tplXmas': {'en': 'Christmas', 'es': 'Navidad'},
    'tplNewYear': {'en': 'New Year', 'es': 'Año Nuevo'},
    'tplHalloween': {'en': 'Halloween', 'es': 'Halloween'},
    'tplLove': {'en': "Valentine's Day", 'es': 'San Valentín'},
    'tplParty': {'en': 'Party (with music)', 'es': 'Fiesta (con música)'},
    'tplOld': {
      'en': 'These effects need firmware 0.7 or newer on the ESP32.',
      'es': 'Estos efectos necesitan el firmware 0.7 o más nuevo en el ESP32.'
    },
    'paint': {'en': 'Paint the sign (LED by LED)', 'es': 'Pintar el letrero (LED por LED)'},
    'studio': {'en': 'Pixel Fox Studio (show designer)', 'es': 'Estudio Pixel Fox (diseñar shows)'},
    'studioDemo': {
      'en': 'Not connected: the studio opens with the demo fox. Connect first to use your sign.',
      'es': 'Sin conexión: el estudio abre con el zorro demo. Conecta primero para usar tu letrero.'
    },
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
