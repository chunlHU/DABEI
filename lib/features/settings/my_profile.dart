import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/app_paths.dart';
import '../../data/providers.dart';
import '../../platform/import_channel.dart';
import '../bookshelf/shelf_pet.dart';
import '../bookshelf/shelf_prefs.dart';
import '../bookshelf/shelf_views.dart' show AvatarDot;

/// 我的形象：头像（几个预设，或者自己选一张图片）、昵称、个性签名。
/// 只存在这台手机上、只在本 App 里显示（不上传，不需要账号）。
class MyProfile {
  const MyProfile({
    this.avatar = ShelfAvatar.leaf,
    this.photo,
    this.nickname = '',
    this.signature = '',
    this.pet = ShelfPet.dog,
  });

  /// 预设头像（[photo] 为空时用）
  final ShelfAvatar avatar;

  /// 自己选的图片（App 私有目录里的相对路径）
  final String? photo;
  final String nickname;
  final String signature;

  /// 书架小宠物
  final ShelfPet pet;

  static const maxNickname = 16;
  static const maxSignature = 40;

  MyProfile copyWith({
    ShelfAvatar? avatar,
    String? photo,
    bool clearPhoto = false,
    String? nickname,
    String? signature,
    ShelfPet? pet,
  }) => MyProfile(
    avatar: avatar ?? this.avatar,
    photo: clearPhoto ? null : (photo ?? this.photo),
    nickname: nickname ?? this.nickname,
    signature: signature ?? this.signature,
    pet: pet ?? this.pet,
  );

  Map<String, dynamic> toJson() => {
    'avatar': avatar.name,
    'photo': photo,
    'nickname': nickname,
    'signature': signature,
    'pet': pet.name,
  };

  factory MyProfile.fromJson(Map<String, dynamic> m) => MyProfile(
    avatar: ShelfAvatar.of(m['avatar'] as String?) ?? ShelfAvatar.leaf,
    photo: m['photo'] is String ? m['photo'] as String : null,
    nickname: m['nickname'] is String ? m['nickname'] as String : '',
    signature: m['signature'] is String ? m['signature'] as String : '',
    pet: ShelfPetX.of(m['pet'] as String?),
  );
}

class MyProfileController extends Notifier<MyProfile> {
  static const key = 'me.profile';

  /// 自己选的图片放在这个文件夹里
  static const dir = 'profile';

  @override
  MyProfile build() {
    unawaited(_load());
    return const MyProfile();
  }

  Future<void> _load() async {
    final repo = ref.read(bookRepositoryProvider);
    final raw = await repo.getSetting(key);
    if (raw != null) {
      try {
        state = MyProfile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        return;
      } on Object {
        // 读不懂就用默认的
      }
    }
    // 第一次：头像沿用书架语录里选过的
    final motto = await repo.getSetting(ShelfMottoController.key);
    if (motto == null) return;
    try {
      final a = ShelfAvatar.of(
        (jsonDecode(motto) as Map<String, dynamic>)['avatar'] as String?,
      );
      if (a != null) state = state.copyWith(avatar: a);
    } on Object {
      // 不管
    }
  }

  Future<void> set(MyProfile next) async {
    final old = state;
    state = next;
    // 换掉或去掉了自己选的图片：旧文件删掉
    if (old.photo != null && old.photo != next.photo) {
      final f = File(ref.read(appPathsProvider).abs(old.photo!));
      if (f.existsSync()) f.deleteSync();
    }
    await ref
        .read(bookRepositoryProvider)
        .setSetting(key, jsonEncode(next.toJson()));
  }

  /// 从相册选一张图片做头像（复制到 App 里）。取消或失败返回 false
  Future<bool> pickPhoto() async {
    final paths = ref.read(appPathsProvider);
    // 每次换一个文件名，免得显示的还是缓存里的旧图
    final rel = p.join(dir, 'avatar_${DateTime.now().millisecondsSinceEpoch}');
    final ok = await ImportChannel.pickImageTo(paths.abs(rel));
    if (!ok) return false;
    await set(state.copyWith(photo: rel));
    return true;
  }
}

final myProfileProvider = NotifierProvider<MyProfileController, MyProfile>(
  MyProfileController.new,
);

/// 圆形头像：自己选的图片，或者预设的小图标
class ProfileAvatar extends ConsumerWidget {
  const ProfileAvatar({super.key, this.size = 52, this.profile});

  final double size;

  /// 不传时用当前的
  final MyProfile? profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final MyProfile me = profile ?? ref.watch(myProfileProvider);
    final photo = me.photo;
    if (photo != null) {
      final file = File(ref.watch(appPathsProvider).abs(photo));
      if (file.existsSync()) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        return ClipOval(
          child: Image.file(
            file,
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: (size * dpr).round(),
            errorBuilder: (_, _, _) => AvatarDot(avatar: me.avatar, size: size),
          ),
        );
      }
    }
    return AvatarDot(avatar: me.avatar, size: size);
  }
}

/// "我的"页面顶部的我的形象：头像、昵称、签名，点一下修改
class ProfileCard extends ConsumerWidget {
  const ProfileCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final me = ref.watch(myProfileProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.hairline, width: hairlineWidth * 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => unawaited(
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ProfilePage()),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
            child: Row(
              children: [
                const ProfileAvatar(size: 52),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        me.nickname.isEmpty ? S.profileNoName : me.nickname,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: AppWeights.semibold,
                          color: me.nickname.isEmpty ? p.inkSoft : p.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        me.signature.isEmpty
                            ? S.profileNoSignature
                            : me.signature,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.45,
                          color: p.inkFaint,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: p.inkFaint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 修改我的形象：头像（预设 / 相册）、昵称、个性签名。改了马上存
class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  late final MyProfile _start = ref.read(myProfileProvider);
  late final _name = TextEditingController(text: _start.nickname);
  late final _sign = TextEditingController(text: _start.signature);

  MyProfileController get _ctl => ref.read(myProfileProvider.notifier);

  @override
  void dispose() {
    _name.dispose();
    _sign.dispose();
    super.dispose();
  }

  void _saveText() => unawaited(
    _ctl.set(
      ref
          .read(myProfileProvider)
          .copyWith(nickname: _name.text.trim(), signature: _sign.text.trim()),
    ),
  );

  Future<void> _pickPhoto() async {
    final toast = Toaster.of(context);
    if (!ImportChannel.supported) {
      unawaited(toast.show(S.profilePhotoUnsupported));
      return;
    }
    try {
      await _ctl.pickPhoto();
    } on Object {
      unawaited(toast.show(S.profilePhotoFailed));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final me = ref.watch(myProfileProvider);
    Widget label(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
      child: Text(
        t,
        style: TextStyle(fontSize: 12, letterSpacing: 0.3, color: p.inkFaint),
      ),
    );
    Widget ring({required bool selected, required Widget child}) =>
        AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? p.accent : Colors.transparent,
              width: 1.8,
            ),
          ),
          child: child,
        );
    return Scaffold(
      appBar: AppBar(title: Text(S.profileTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Center(child: ProfileAvatar(size: 88, profile: me)),
          label(S.profileAvatar),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final a in ShelfAvatar.values)
                Semantics(
                  button: true,
                  selected: me.photo == null && me.avatar == a,
                  label: S.profileAvatarPreset,
                  child: GestureDetector(
                    onTap: () => unawaited(
                      _ctl.set(me.copyWith(avatar: a, clearPhoto: true)),
                    ),
                    child: ring(
                      selected: me.photo == null && me.avatar == a,
                      child: AvatarDot(avatar: a, size: 40),
                    ),
                  ),
                ),
              Semantics(
                button: true,
                selected: me.photo != null,
                label: S.profilePickPhoto,
                child: GestureDetector(
                  onTap: () => unawaited(_pickPhoto()),
                  child: ring(
                    selected: me.photo != null,
                    child: me.photo != null
                        ? ProfileAvatar(size: 40, profile: me)
                        : Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: p.hairline),
                            ),
                            child: Icon(
                              Icons.add_photo_alternate_outlined,
                              size: 19,
                              color: p.inkSoft,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            S.profilePhotoHint,
            style: TextStyle(fontSize: 11.5, color: p.inkFaint),
          ),
          // 书架小宠物：头像下面、昵称上面
          label(S.profilePet),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final pet in ShelfPet.values)
                Semantics(
                  button: true,
                  selected: me.pet == pet,
                  label: pet.label,
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () => unawaited(_ctl.set(me.copyWith(pet: pet))),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: 58,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: me.pet == pet ? p.accentWash : p.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: me.pet == pet ? p.accentSoft : p.hairline,
                          width: me.pet == pet ? 1.2 : hairlineWidth * 1.5,
                        ),
                      ),
                      child: Column(
                        children: [
                          IgnorePointer(
                            child: pet == ShelfPet.none
                                ? SizedBox(
                                    width: 40,
                                    height: 40,
                                    child: Icon(
                                      Icons.block_rounded,
                                      size: 18,
                                      color: p.inkFaint,
                                    ),
                                  )
                                : ShelfPetView(
                                    pet: pet,
                                    size: 40,
                                    // 选中的那只在这里也动一动
                                    idle: me.pet == pet,
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            S.profilePetHint,
            style: TextStyle(fontSize: 11.5, color: p.inkFaint),
          ),
          label(S.profileNickname),
          TextField(
            controller: _name,
            maxLength: MyProfile.maxNickname,
            decoration: InputDecoration(hintText: S.profileNoName),
            onChanged: (_) => _saveText(),
          ),
          label(S.profileSignature),
          TextField(
            controller: _sign,
            maxLength: MyProfile.maxSignature,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(hintText: S.profileNoSignature),
            onChanged: (_) => _saveText(),
          ),
        ],
      ),
    );
  }
}
