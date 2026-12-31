import 'package:dio/dio.dart' show ResponseBody;
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';

import '../core/support.dart';

const signInRequest = 'POST /api/v1/session';
const secondStepRequest = 'POST /api/v1/session/second-step';
const theProof = 'a-proof-of-the-first-step';

/// The answer to a right password of a member who has two-step sign-in on.
ResponseBody secondStep() => json(
  202,
  SecondStep.fromJson({
    'code': 'second_step_needed',
    'message': 'Server words about a code.',
    'proof': theProof,
    'expires_at': '2099-01-01T00:05:00Z',
  }).toJson(),
);

const theKey = 'JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP';
const theUri = 'otpauth://totp/Homeganizr:sam%40example.test?secret=$theKey&issuer=Homeganizr';

Map<String, Object?> twoStep({int? left}) =>
    TwoStep.fromJson({'enabled': left != null, 'recovery_codes_left': ?left}).toJson();

Map<String, Object?> twoStepSetup() =>
    TwoStepSetup.fromJson({'secret': theKey, 'uri': theUri, 'expires_at': '2099-01-01T00:15:00Z'}).toJson();

final theCodes = [for (var i = 0; i < 10; i++) 'ABC$i-DEFG-HJKM-NPQR'];
Map<String, Object?> recoveryCodes() => RecoveryCodes.fromJson({'recovery_codes': theCodes}).toJson();
