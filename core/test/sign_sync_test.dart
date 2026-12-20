import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

Map<String, dynamic> _cfg({bool sendOn = false, int send = 1, int recv = 1}) => {
      'if': {
        'sync': {
          'send': {'en': sendOn, 'grp': send},
          'recv': {'grp': recv},
        }
      }
    };

/// What the board holds after a partial cfg.json post.
Map<String, dynamic> _apply(Map<String, dynamic> cur, Map<String, dynamic> part) {
  Map<String, dynamic> merge(Map<String, dynamic> a, Map b) {
    final out = {...a};
    b.forEach((k, v) {
      out['$k'] = v is Map && out[k] is Map ? merge((out[k] as Map).cast(), v) : v;
    });
    return out;
  }

  return merge(cur, part);
}

void main() {
  test('leader, follower and alone read back as their role', () {
    final base = _cfg();
    expect(syncRole(_apply(base, syncLeaderCfg(base))), SyncRole.leader);
    expect(syncRole(_apply(base, syncFollowerCfg(base))), SyncRole.follower);
    final f = _apply(base, syncFollowerCfg(base));
    expect(syncRole(_apply(f, syncAloneCfg(f))), SyncRole.alone);
  });

  test('a stock WLED board is alone and leaving changes nothing', () {
    expect(syncRole(const {}), SyncRole.alone);
    expect(syncRole(_cfg(sendOn: true)), SyncRole.alone);
    expect(syncAloneCfg(_cfg()), isEmpty);
  });

  test('the installer\'s own sync groups are kept', () {
    final own = _cfg(sendOn: true, send: 2, recv: 2);
    final f = _apply(own, syncFollowerCfg(own));
    expect((((f['if'] as Map)['sync'] as Map)['recv'] as Map)['grp'], 2 | pfSyncGroup);
    expect((((f['if'] as Map)['sync'] as Map)['send'] as Map)['en'], isTrue);
    final back = _apply(f, syncAloneCfg(f));
    expect((((back['if'] as Map)['sync'] as Map)['recv'] as Map)['grp'], 2);
  });

  test('a former leader stops sending when it follows', () {
    final l = _apply(_cfg(), syncLeaderCfg(_cfg()));
    final f = _apply(l, syncFollowerCfg(l));
    expect(syncRole(f), SyncRole.follower);
    expect((((f['if'] as Map)['sync'] as Map)['send'] as Map)['en'], isFalse);
  });
}
