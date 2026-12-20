/// Several signs playing together with WLED's own sync (UDP on the shop
/// network): one leader sends its changes (effect, colours, brightness,
/// options, presets and playlists), the others follow. Only works when all
/// boards are on the same Wi-Fi, not on their own hotspots.
///
/// Pixel Fox uses its own sync group and changes only that group's bits,
/// so sync the installer set up with other WLED lights is kept.
library;

/// WLED sync group used by Pixel Fox (group 8, bit 0x80).
const pfSyncGroup = 0x80;

/// WLED's default group (group 1), used when nothing else is left.
const _defaultGroup = 1;

enum SyncRole { alone, leader, follower }

Map<String, dynamic> _syncOf(Map<String, dynamic> cfg) =>
    (((cfg['if'] as Map?)?['sync'] as Map?) ?? const {}).cast<String, dynamic>();

int _grp(Map<String, dynamic> sync, String side) => ((sync[side] as Map?)?['grp'] as num?)?.toInt() ?? 0;

Map<String, dynamic> _wrap(Map<String, dynamic> send, Map<String, dynamic> recv) => {
      'if': {
        'sync': {
          if (send.isNotEmpty) 'send': send,
          if (recv.isNotEmpty) 'recv': recv,
        }
      }
    };

/// cfg.json part that makes the sign (with [current] cfg.json) the leader:
/// it sends every change to the Pixel Fox group and stops following it.
Map<String, dynamic> syncLeaderCfg(Map<String, dynamic> current) {
  final s = _syncOf(current);
  return _wrap(
    // dir: changes from the app / API, presets and playlists; btn: buttons.
    {'en': true, 'dir': true, 'btn': true, 'ret': 1, 'grp': pfSyncGroup},
    {'grp': _grp(s, 'recv') & ~pfSyncGroup},
  );
}

/// cfg.json part that makes the sign follow the leader.
Map<String, dynamic> syncFollowerCfg(Map<String, dynamic> current) {
  final s = _syncOf(current);
  final send = _grp(s, 'send');
  return _wrap(
    // A former leader stops sending to the Pixel Fox group.
    send & pfSyncGroup != 0 ? {'en': false, 'grp': _orDefault(send & ~pfSyncGroup)} : const {},
    {'bri': true, 'col': true, 'fx': true, 'pal': true, 'seg': true, 'grp': _grp(s, 'recv') | pfSyncGroup},
  );
}

/// cfg.json part that takes the sign out of the Pixel Fox group, undoing
/// only what Pixel Fox set (empty when there is nothing to undo).
Map<String, dynamic> syncAloneCfg(Map<String, dynamic> current) {
  final s = _syncOf(current);
  final send = _grp(s, 'send'), recv = _grp(s, 'recv');
  final out = _wrap(
    send & pfSyncGroup != 0 ? {'en': false, 'grp': _orDefault(send & ~pfSyncGroup)} : const {},
    recv & pfSyncGroup != 0 ? {'grp': _orDefault(recv & ~pfSyncGroup)} : const {},
  );
  return ((out['if'] as Map)['sync'] as Map).isEmpty ? const {} : out;
}

int _orDefault(int g) => g == 0 ? _defaultGroup : g;

/// The sign's role, read from its cfg.json.
SyncRole syncRole(Map<String, dynamic> cfg) {
  final s = _syncOf(cfg);
  final send = (s['send'] as Map?) ?? const {};
  if (send['en'] == true && _grp(s, 'send') & pfSyncGroup != 0) return SyncRole.leader;
  if (_grp(s, 'recv') & pfSyncGroup != 0) return SyncRole.follower;
  return SyncRole.alone;
}
