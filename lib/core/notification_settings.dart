/// Preferencias de avisos del trabajador.
///
/// Se guardan por usuario en el almacenamiento local y las usa tanto la app
/// como la revisión en segundo plano.
class NotificationSettings {
  const NotificationSettings({
    this.enabled = true,
    this.sound = true,
    this.vibration = true,
    this.permissionAsked = false,
  });

  /// Avisos de nuevas asignaciones y cambios de estado.
  final bool enabled;

  /// Reproducir el sonido propio de SnapRoll.
  final bool sound;

  /// Vibrar al mostrar el aviso.
  final bool vibration;

  /// Ya se pidió permiso de notificaciones (Android 13+/iOS) al menos una vez.
  final bool permissionAsked;

  NotificationSettings copyWith({
    bool? enabled,
    bool? sound,
    bool? vibration,
    bool? permissionAsked,
  }) {
    return NotificationSettings(
      enabled: enabled ?? this.enabled,
      sound: sound ?? this.sound,
      vibration: vibration ?? this.vibration,
      permissionAsked: permissionAsked ?? this.permissionAsked,
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'sound': sound,
    'vibration': vibration,
    'permission_asked': permissionAsked,
  };

  /// Tolera archivos incompletos o dañados sin romper la configuración.
  factory NotificationSettings.fromJson(Map<String, dynamic>? json) {
    bool read(String key, bool fallback) {
      final value = json?[key];
      return value is bool ? value : fallback;
    }

    return NotificationSettings(
      enabled: read('enabled', true),
      sound: read('sound', true),
      vibration: read('vibration', true),
      permissionAsked: read('permission_asked', false),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is NotificationSettings &&
        other.enabled == enabled &&
        other.sound == sound &&
        other.vibration == vibration &&
        other.permissionAsked == permissionAsked;
  }

  @override
  int get hashCode => Object.hash(enabled, sound, vibration, permissionAsked);
}
