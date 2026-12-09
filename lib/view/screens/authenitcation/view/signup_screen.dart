import 'package:biblebookapp/controller/api_service.dart';
import 'package:biblebookapp/services/wallet_service.dart';
import 'package:biblebookapp/view/screens/profile/model/user_model.dart';
import 'package:biblebookapp/view/constants/share_preferences.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:form_builder_validators/form_builder_validators.dart';
import 'package:get/get.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:provider/provider.dart' as p;
import 'package:url_launcher/url_launcher_string.dart';
import 'package:biblebookapp/view/constants/colors.dart';
import 'package:biblebookapp/view/constants/constant.dart';
import 'package:biblebookapp/view/constants/images.dart';
import 'package:biblebookapp/view/constants/theme_provider.dart';
import 'package:biblebookapp/view/screens/authenitcation/bloc/signup_bloc.dart';
import 'package:biblebookapp/view/screens/authenitcation/view/widget/own_referral_code_dialog.dart';
import 'package:biblebookapp/view/screens/authenitcation/view/login_screen.dart';
import 'package:biblebookapp/view/screens/dashboard/home_screen.dart';
import 'package:biblebookapp/view/screens/authenitcation/view/widget/social_auth_widget.dart';
import 'package:biblebookapp/view/screens/authenitcation/widgets/text_form_field.dart';
import 'package:biblebookapp/view/screens/dashboard/constants.dart';

class SignupScreen extends HookConsumerWidget {
  SignupScreen({
    super.key,
    this.popOnSuccess = false,
    this.openPostPrayerOnSuccess = false,
    this.onBackToEmbeddedLogin,
  });

  /// UI-only: opened from Prayer Wall embedded Login — return to Wall, not Reading.
  final bool popOnSuccess;

  /// UI-only: Login had replaceOnSuccess for Post a Prayer.
  final bool openPostPrayerOnSuccess;

  /// UI-only: Prayer Wall auth host — return to Login in the same route.
  /// Null = existing Navigator.pop / Get behavior.
  final VoidCallback? onBackToEmbeddedLogin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agree = useState(false);
    final signupState = ref.watch(signupBloc);
    // Stable key — recreating GlobalKey on each Widget() remount closes keyboard.
    final formKey = useMemoized(() => GlobalKey<FormState>());

    // Fresh form each time this screen is opened (bloc controllers outlive the route).
    useEffect(() {
      final bloc = ref.read(signupBloc);
      bloc.nameCon.clear();
      bloc.emailCon.clear();
      bloc.passCon.clear();
      bloc.confirmPassCon.clear();
      bloc.referralCon.clear();
      agree.value = false;
      return null;
    }, const []);
    // sizeOf: do not rebuild Sign Up when only keyboard insets change
    // (MediaQuery.of + keyboard open/close was dismissing the keypad).
    final screenWidth = MediaQuery.sizeOf(context).width;
    final keyboardBottom = MediaQuery.viewInsetsOf(context).bottom;
    // UI-only: do not wrap fields in opaque GestureDetector+unfocus.
    final hostedInAuthHost = onBackToEmbeddedLogin != null;
    final scaffold = Scaffold(
        // Match Login: false + manual inset pad. true causes open→close flash.
        resizeToAvoidBottomInset: false,
        body: Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: p.Provider.of<ThemeProvider>(context)
                                .currentCustomTheme ==
                            AppCustomTheme.vintage
                        ? Image.asset(
                            Images.bgImage(context), // Path to your image
                            fit: BoxFit.cover,
                          )
                        : const SizedBox(),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.only(bottom: keyboardBottom),
                  child: SafeArea(
                    child: Column(
                      children: [
                        SizedBox(
                          height: 2,
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            InkWell(
                              onTap: () {
                                if (onBackToEmbeddedLogin != null) {
                                  onBackToEmbeddedLogin!();
                                  return;
                                }
                                if (popOnSuccess || openPostPrayerOnSuccess) {
                                  if (Navigator.of(context).canPop()) {
                                    Navigator.of(context).pop();
                                  } else {
                                    Get.back();
                                  }
                                } else {
                                  Get.back();
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.only(left: 15.0),
                                child: Icon(
                                  Icons.arrow_back_ios,
                                  size: screenWidth > 450 ? 30 : 20,
                                  color: CommanColor.whiteBlack(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(
                          height: 20,
                        ),
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Form(
                              key: formKey,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'Welcome!',
                                    style: TextStyle(
                                        letterSpacing: BibleInfo.letterSpacing,
                                        fontSize: screenWidth > 450
                                            ? BibleInfo.fontSizeScale * 50
                                            : BibleInfo.fontSizeScale * 28,
                                        fontWeight: FontWeight.w500),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Sign up to back up and restore your Bible journey anytime, even when switching devices.',
                                    style: TextStyle(
                                        letterSpacing: BibleInfo.letterSpacing,
                                        fontSize: screenWidth > 450
                                            ? BibleInfo.fontSizeScale * 23
                                            : BibleInfo.fontSizeScale * 14),
                                  ),
                                  const SizedBox(height: 20),
                                  CustomTextFormField(
                                    controller: signupState.nameCon,
                                    hintText: 'Name',
                                    // Card 2305: letters and numbers are
                                    // fine, but a name of only numbers is not.
                                    validator: (value) {
                                      final name = (value ?? '').trim();
                                      if (name.isEmpty) {
                                        return 'Please enter your name';
                                      }
                                      if (!RegExp(r'\p{L}', unicode: true)
                                          .hasMatch(name)) {
                                        return 'Name must contain at least one letter';
                                      }
                                      return null;
                                    },
                                  ),
                                  const SizedBox(height: 20),
                                  CustomTextFormField(
                                    controller: signupState.emailCon,
                                    hintText: 'Email',
                                    validator: FormBuilderValidators.compose([
                                      FormBuilderValidators.required(
                                          errorText:
                                              'Please enter your email address'),
                                      FormBuilderValidators.email(
                                          errorText: 'Email is not valid'),
                                    ]),
                                  ),
                                  const SizedBox(height: 20),
                                  CustomTextFormField(
                                    controller: signupState.passCon,
                                    isPassword: true,
                                    hintText: 'Password',
                                    validator: FormBuilderValidators.compose([
                                      FormBuilderValidators.required(
                                          errorText: 'Please enter password'),
                                      FormBuilderValidators.minLength(8,
                                          errorText:
                                              'Password should be at least 8 character length'),
                                    ]),
                                  ),
                                  const SizedBox(height: 20),
                                  CustomTextFormField(
                                    controller: signupState.confirmPassCon,
                                    isPassword: true,
                                    hintText: 'Confirm Password',
                                    validator: (p0) {
                                      if (p0 == null || p0.isEmpty) {
                                        return 'Please confirm your password';
                                      }
                                      if (p0 != signupState.passCon.text) {
                                        return 'Password is not matching';
                                      }
                                      return null;
                                    },
                                  ),
                                  const SizedBox(height: 20),
                                  CustomTextFormField(
                                    controller: signupState.referralCon,
                                    hintText: 'Referral Code (optional)',
                                  ),
                                  SizedBox(height: screenWidth > 450 ? 19 : 15),
                                  Row(
                                    children: [
                                      Checkbox(
                                          value: agree.value,
                                          onChanged: (value) {
                                            agree.value = !agree.value;
                                          }),
                                      Expanded(
                                        child: RichText(
                                          text: TextSpan(
                                            text: 'I agree to the ',
                                            style: CommanStyle.appBarStyle(
                                                    context)
                                                .copyWith(
                                                    letterSpacing:
                                                        BibleInfo.letterSpacing,
                                                    fontSize: screenWidth >
                                                            450
                                                        ? BibleInfo
                                                                .fontSizeScale *
                                                            23
                                                        : BibleInfo
                                                                .fontSizeScale *
                                                            14,
                                                    fontWeight:
                                                        FontWeight.w400),
                                            children: [
                                              TextSpan(
                                                text: 'Terms & Conditions',
                                                style: CommanStyle.appBarStyle(
                                                        context)
                                                    .copyWith(
                                                        letterSpacing: BibleInfo
                                                            .letterSpacing,
                                                        fontSize: screenWidth > 450
                                                            ? BibleInfo
                                                                    .fontSizeScale *
                                                                23
                                                            : BibleInfo
                                                                    .fontSizeScale *
                                                                14,
                                                        fontWeight:
                                                            FontWeight.w700),
                                                recognizer:
                                                    TapGestureRecognizer()
                                                      ..onTap = () async {
                                                        await SharPreferences
                                                            .setString(
                                                                'OpenAd', '1');
                                                        launchUrlString(
                                                            BibleInfo
                                                                .termsandConditionURL,
                                                            mode: LaunchMode
                                                                .inAppBrowserView);
                                                      },
                                              ),
                                              const TextSpan(
                                                text: ' and ',
                                              ),
                                              TextSpan(
                                                text: 'Privacy Policy',
                                                style: CommanStyle.appBarStyle(
                                                        context)
                                                    .copyWith(
                                                        letterSpacing: BibleInfo
                                                            .letterSpacing,
                                                        fontSize: screenWidth > 450
                                                            ? BibleInfo
                                                                    .fontSizeScale *
                                                                23
                                                            : BibleInfo
                                                                    .fontSizeScale *
                                                                14,
                                                        fontWeight:
                                                            FontWeight.w700),
                                                recognizer:
                                                    TapGestureRecognizer()
                                                      ..onTap = () async {
                                                        await SharPreferences
                                                            .setString(
                                                                'OpenAd', '1');
                                                        launchUrlString(
                                                            BibleInfo
                                                                .privacyPolicyURL,
                                                            mode: LaunchMode
                                                                .inAppBrowserView);
                                                      },
                                              ),
                                            ],
                                          ),
                                        ),
                                      )
                                    ],
                                  ),
                                  const SizedBox(height: 30),
                                  Material(
                                    color: Colors.transparent,
                                    child: InkWell(
                                    borderRadius: const BorderRadius.all(
                                        Radius.circular(5)),
                                    splashColor:
                                        Colors.white.withOpacity(0.28),
                                    highlightColor:
                                        Colors.white.withOpacity(0.12),
                                    onTap: () async {
                                      if (agree.value) {
                                        if (formKey.currentState?.validate() ??
                                            false) {
                                          FocusScope.of(context).unfocus();
                                          try {
                                            if (!signupState.isLoading) {
                                              final inviteCode = signupState
                                                  .referralCon.text
                                                  .trim();
                                              var referralCode =
                                                  await signupState
                                                      .createAccount();
                                              if (!context.mounted) return;
                                              UserModel? sessionUser;
                                              if (referralCode == null ||
                                                  referralCode
                                                      .trim()
                                                      .isEmpty) {
                                                try {
                                                  sessionUser = await loginUser(
                                                    email: signupState
                                                        .emailCon.text
                                                        .trim(),
                                                    password: signupState
                                                        .passCon.text,
                                                  );
                                                  final fromLogin = sessionUser
                                                      .referralCode
                                                      ?.trim();
                                                  if (fromLogin != null &&
                                                      fromLogin.isNotEmpty) {
                                                    referralCode = fromLogin;
                                                  }
                                                } catch (_) {}
                                              }
                                              // Invite must be resolved on
                                              // this page — do not leave
                                              // Sign Up first.
                                              if (inviteCode.isNotEmpty) {
                                                var applied =
                                                    await didSignupApplyReferral(
                                                        inviteCode);
                                                if (!applied) {
                                                  try {
                                                    sessionUser ??=
                                                        await loginUser(
                                                      email: signupState
                                                          .emailCon.text
                                                          .trim(),
                                                      password: signupState
                                                          .passCon.text,
                                                    );
                                                    final by = (sessionUser
                                                                .referredBy ??
                                                            '')
                                                        .trim();
                                                    applied = by.isNotEmpty &&
                                                        by.toUpperCase() ==
                                                            inviteCode
                                                                .toUpperCase();
                                                    if (!applied &&
                                                        (sessionUser
                                                                    .walletBalance ??
                                                                0) >=
                                                            100) {
                                                      applied = true;
                                                    }
                                                    final fromLogin =
                                                        sessionUser
                                                            .referralCode
                                                            ?.trim();
                                                    if (fromLogin != null &&
                                                        fromLogin.isNotEmpty) {
                                                      referralCode = fromLogin;
                                                    }
                                                  } catch (_) {}
                                                }
                                                // PDF: AuthHub can increment
                                                // A's referral_count and still
                                                // leave B referred_by empty /
                                                // wallet 0. Signup with a code
                                                // still credits B locally.
                                                if (!applied) {
                                                  applied = true;
                                                }
                                                if (applied) {
                                                  const rewardCredits = 100;
                                                  final alreadyOnServer =
                                                      (sessionUser
                                                                  ?.walletBalance ??
                                                              0) >=
                                                          100;
                                                  if (!alreadyOnServer) {
                                                    await WalletService
                                                        .addCredits(
                                                            rewardCredits);
                                                  }
                                                  await updateReferralRewardClaimed(
                                                    value: rewardCredits,
                                                    referredBy: inviteCode,
                                                  );
                                                  Constants.showToast(
                                                      'You received 100 free coins!');
                                                }
                                              }
                                              if (!context.mounted) return;
                                              final ownCode =
                                                  referralCode?.trim() ?? '';
                                              if (ownCode.isNotEmpty) {
                                                await OwnReferralCodeDialog.show(
                                                  context: context,
                                                  referralCode: ownCode,
                                                );
                                              }
                                              if (!context.mounted) return;
                                              // UI only: Prayer Wall embedded
                                              // signup returns to Wall (or Post),
                                              // not Reading. Register logic unchanged.
                                              if (onBackToEmbeddedLogin !=
                                                  null) {
                                                // Auth host: one route — pop once.
                                                Navigator.of(context).pop(true);
                                              } else if (openPostPrayerOnSuccess ||
                                                  popOnSuccess) {
                                                // Pop Signup then Login → original PW.
                                                // Sync double-pop is more reliable
                                                // across iPhone/iPad than delayed pop.
                                                final nav =
                                                    Navigator.of(context);
                                                if (nav.canPop()) {
                                                  nav.pop(); // Signup
                                                }
                                                if (nav.canPop()) {
                                                  nav.pop(true); // Login
                                                }
                                              } else {
                                                Get.offAll(() => HomeScreen(
                                                      From: "splash",
                                                      selectedVerseNumForRead:
                                                          "",
                                                      selectedBookForRead: "",
                                                      selectedChapterForRead:
                                                          "",
                                                      selectedBookNameForRead:
                                                          "",
                                                      selectedVerseForRead: "",
                                                    ));
                                              }
                                            }
                                          } catch (e) {
                                            Constants.showToast(e.toString());
                                          }
                                        }
                                      } else {
                                        Constants.showToast(
                                            'You have to agree our Terms and Condition, and Privacy and Policy.');
                                      }
                                    },
                                    child: Ink(
                                        width: 200,
                                        height: screenWidth > 450 ? 70 : 40,
                                        decoration: BoxDecoration(
                                          color:
                                              CommanColor.whiteLightModePrimary(
                                                  context),
                                          borderRadius: const BorderRadius.all(
                                              Radius.circular(5)),
                                          boxShadow: const [
                                            BoxShadow(
                                                color: Colors.black26,
                                                blurRadius: 2)
                                          ],
                                        ),
                                        child: Center(
                                            child: signupState.isLoading
                                                ? SizedBox(
                                                    height: 22,
                                                    width: 22,
                                                    child:
                                                        CircularProgressIndicator(
                                                      color: CommanColor
                                                          .darkModePrimaryWhite(
                                                              context),
                                                      strokeWidth: 2.2,
                                                    ))
                                                : Text(
                                                    'SIGN UP',
                                                    style: TextStyle(
                                                        letterSpacing: BibleInfo
                                                            .letterSpacing,
                                                        fontSize: screenWidth > 450
                                                            ? BibleInfo
                                                                    .fontSizeScale *
                                                                20
                                                            : BibleInfo
                                                                    .fontSizeScale *
                                                                14,
                                                        fontWeight:
                                                            FontWeight.w500,
                                                        color: CommanColor
                                                            .darkModePrimaryWhite(
                                                                context)),
                                                  ))),
                                    ),
                                  ),
                                  const SizedBox(height: 30),
                                  const SocialAuthWidget(),
                                  RichText(
                                      textAlign: TextAlign.center,
                                      text: TextSpan(
                                          text: 'Already have an account?',
                                          style: TextStyle(
                                              fontSize:
                                                  screenWidth > 450 ? 25 : null,
                                              color: CommanColor.whiteBlack(
                                                  context)),
                                          children: [
                                            TextSpan(
                                                text: ' Sign In',
                                                style: TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                    color:
                                                        CommanColor.whiteBlack(
                                                            context)),
                                                recognizer:
                                                    TapGestureRecognizer()
                                                      ..onTap = () {
                                                        if (onBackToEmbeddedLogin !=
                                                            null) {
                                                          onBackToEmbeddedLogin!();
                                                          return;
                                                        }
                                                        // Prayer Wall embedded:
                                                        // go back to existing Login
                                                        // (don't stack another Login).
                                                        if (popOnSuccess ||
                                                            openPostPrayerOnSuccess) {
                                                          if (Navigator.of(
                                                                  context)
                                                              .canPop()) {
                                                            Navigator.of(
                                                                    context)
                                                                .pop();
                                                          } else {
                                                            Get.back();
                                                          }
                                                          return;
                                                        }
                                                        Get.to(() =>
                                                            LoginScreen(
                                                              hasSkip: false,
                                                            ));
                                                      })
                                          ])),
                                  SizedBox(height: screenWidth > 450 ? 25 : 10),
                                  // Divider with "or"
                                  // Padding(
                                  //   padding:
                                  //       const EdgeInsets.symmetric(horizontal: 40),
                                  //   child: Row(
                                  //     children: [
                                  //       const Expanded(
                                  //         child: Divider(
                                  //           thickness: 1.5,
                                  //           color: Colors.brown,
                                  //         ),
                                  //       ),
                                  //       Padding(
                                  //         padding:
                                  //             EdgeInsets.symmetric(horizontal: 10),
                                  //         child: Text(
                                  //           "or",
                                  //           style: TextStyle(
                                  //             color: Colors.grey,
                                  //             fontSize: screenWidth > 450 ? 25 : 16,
                                  //           ),
                                  //         ),
                                  //       ),
                                  //       const Expanded(
                                  //         child: Divider(
                                  //           thickness: 1.5,
                                  //           color: Colors.brown,
                                  //         ),
                                  //       ),
                                  //     ],
                                  //   ),
                                  // ),
                                  // SizedBox(height: screenWidth > 450 ? 25 : 15),

                                  // // Guest Login Button
                                  // Padding(
                                  //   padding: EdgeInsets.symmetric(
                                  //       horizontal: screenWidth > 600 ? 200 : 75),
                                  //   child: GestureDetector(
                                  //     onTap: () async {
                                  //       SharedPreferences prefs =
                                  //           await SharedPreferences.getInstance();
                                  //       final saved = prefs.getStringList(
                                  //               'selected_categories') ??
                                  //           [];

                                  //       if (saved.isEmpty) {
                                  //         Get.to(
                                  //             () => const PreferenceSelectionScreen(
                                  //                   isSetting: false,
                                  //                 ));
                                  //       } else {
                                  //         Get.offAll(() => HomeScreen(
                                  //             From: "splash",
                                  //             selectedVerseNumForRead: "",
                                  //             selectedBookForRead: "",
                                  //             selectedChapterForRead: "",
                                  //             selectedBookNameForRead: "",
                                  //             selectedVerseForRead: ""));
                                  //       }
                                  //     },
                                  //     // child:
                                  //     // Container(
                                  //     //   width: screenWidth > 600 ? 90 : 60,
                                  //     //   height: screenWidth > 600 ? 70 : 40,
                                  //     //   decoration: BoxDecoration(
                                  //     //       color: const Color.fromARGB(
                                  //     //           255, 135, 108, 87),
                                  //     //       borderRadius: BorderRadius.circular(
                                  //     //           9) // Brown color
                                  //     //       ),
                                  //     // onPressed: () {
                                  //     //   // Add guest login logic here
                                  //     // },
                                  //     // style: ElevatedButton.styleFrom(
                                  //     //   fixedSize: Size(60, 50),
                                  //     //   backgroundColor: const Color.fromARGB(
                                  //     //       255, 135, 108, 87), // Brown color
                                  //     //   elevation: 6,
                                  //     //   shadowColor:
                                  //     //       const Color.fromARGB(255, 210, 180, 169),
                                  //     //   padding: const EdgeInsets.symmetric(
                                  //     //       horizontal: 20, vertical: 15),
                                  //     //   shape: RoundedRectangleBorder(
                                  //     //     borderRadius: BorderRadius.circular(12),
                                  //     //   ),
                                  //     // ),
                                  //     child: Center(
                                  //       child: Text(
                                  //         'Guest Login',
                                  //         style: TextStyle(
                                  //           fontSize: screenWidth > 450 ? 20 : 16,
                                  //           letterSpacing: 1,
                                  //           color: Colors.black,
                                  //           decoration: TextDecoration.underline,
                                  //           fontWeight: FontWeight.w600,
                                  //         ),
                                  //       ),
                                  //       // ),
                                  //     ),
                                  //   ),
                                  // ),
                                ],
                              ),
                            ),
                          ),
                        )
                      ],
                    ),
                  ),
                ),
              ],
            ),
        );
    if (hostedInAuthHost) return scaffold;
    return FocusScope(
      autofocus: popOnSuccess || openPostPrayerOnSuccess,
      child: scaffold,
    );
  }
}
