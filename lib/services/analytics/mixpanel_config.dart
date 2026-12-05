import 'package:biblebookapp/view/constants/assets_constants.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Mixpanel project tokens and environment switch for Old Paper apps.
///
/// Tokens live in `.env` (not committed Dart). [useProdToken] follows
/// `MIXPANEL_USE_PROD` (`1` = Prod, `0` = Test).
class MixpanelConfig {
  MixpanelConfig._();

  static const String configUrlBase =
      'https://bibleoffice.com/app-config/mixpanel.php';

  static bool get isProd {
    final flag = (dotenv.env[AssetsConstants.mixpanelUseProdKey] ?? '1').trim();
    return flag == '1' || flag.toLowerCase() == 'true';
  }

  /// 1 = prod, 0 = test (mirrors env for call sites that need an int).
  static int get useProdToken => isProd ? 1 : 0;

  static String get token {
    final key = isProd
        ? AssetsConstants.mixpanelProdTokenKey
        : AssetsConstants.mixpanelTestTokenKey;
    return (dotenv.env[key] ?? '').trim();
  }

  static String get environment => isProd ? 'prod' : 'test';
}
