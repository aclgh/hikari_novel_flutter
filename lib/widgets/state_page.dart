import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hikari_novel_flutter/models/custom_exception.dart';
import 'package:hikari_novel_flutter/router/route_path.dart';
import 'package:wx_divider/wx_divider.dart';

class ErrorMessage extends StatelessWidget {
  const ErrorMessage({super.key, required this.msg, required this.action, this.buttonText = "retry", this.iconData = Icons.refresh, this.verifyUrl});

  final String msg;
  final Function()? action;
  final String buttonText;
  final IconData iconData;
  final String? verifyUrl;

  @override
  Widget build(BuildContext context) {
    final showVerifyButton = isCloudflareChallengeMessage(msg) || isCloudflare403Message(msg);
    final showLoginButton = isLoginRequiredMessage(msg);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            "error".tr,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary),
          ),
          Padding(padding: EdgeInsets.symmetric(vertical: 10, horizontal: 20), child: _buildErrorInfo()),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              if (showVerifyButton)
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final ok = await Get.toNamed(RoutePath.cfVerify, arguments: verifyUrl != null ? {"url": verifyUrl} : null);
                    if (ok == true) {
                      action?.call();
                    }
                  },
                  icon: const Icon(Icons.verified_user_outlined),
                  label: Text("go_to_verify".tr),
                ),
              if (showLoginButton)
                FilledButton.tonalIcon(onPressed: () => Get.toNamed(RoutePath.login), icon: const Icon(Icons.login), label: Text("go_to_login".tr)),
              if (action != null) FilledButton.icon(onPressed: action, icon: Icon(iconData), label: Text(buttonText.tr)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildErrorInfo() {
    if (isSpecificMessage(msg)) {
      return _getCommonErrorInfoView(msg);
    } else {
      return SingleChildScrollView(child: Text(msg));
    }
  }
}

class LoadingPage extends StatelessWidget {
  const LoadingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.surface,
      child: const Center(child: CircularProgressIndicator()),
    );
  }
}

class LogoPage extends StatelessWidget {
  const LogoPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(child: Image.asset("assets/images/logo_transparent.png", width: 150, height: 150));
  }
}

class PleaseSelectPage extends StatelessWidget {
  const PleaseSelectPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.ads_click, size: 48),
          const SizedBox(height: 16),
          Text("please_select_type".tr, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class EmptyPage extends StatelessWidget {
  final Function()? onRefresh;

  const EmptyPage({super.key, this.onRefresh});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.inbox, size: 48),
          const SizedBox(height: 16),
          Text("empty_content".tr, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          onRefresh != null ? TextButton.icon(onPressed: onRefresh, icon: Icon(Icons.refresh), label: Text("refresh".tr)) : const SizedBox(),
        ],
      ),
    );
  }
}

Widget _getCommonErrorInfoView(String msg) {
  late String tip;
  if (isCloudflareChallengeMessage(msg)) {
    tip = "cloudflare_challenge_exception_tip".tr;
  } else if (isCloudflare403Message(msg)) {
    tip = "cloudflare_403_exception_tip".tr;
  } else if (isRateLimitMessage(msg)) {
    tip = "rate_limit_exception_tip".tr;
  } else if (isServiceUnavailableMessage(msg)) {
    tip = "service_unavailable_exception_tip".tr;
  } else if (isLoginRequiredMessage(msg)) {
    tip = "login_required_exception_tip".tr;
  } else {
    tip = msg;
  }

  return SingleChildScrollView(
    child: Column(
      children: [
        Text(tip),
        const SizedBox(height: 6),
        WxDivider(pattern: WxDivider.dashed, color: Theme.of(Get.context!).colorScheme.onSurface, child: Text("Raw Message")),
        const SizedBox(height: 6),
        Text(msg),
      ],
    ),
  );
}

Future showErrorDialog(String msg, List<Widget> actions) {
  late Widget content;
  if (isSpecificMessage(msg)) {
    content = _getCommonErrorInfoView(msg);
  } else {
    content = SingleChildScrollView(child: Text(msg));
  }

  final showVerifyButton = isCloudflareChallengeMessage(msg) || isCloudflare403Message(msg);
  final showLoginButton = isLoginRequiredMessage(msg);
  final dialogActions = <Widget>[
    if (showVerifyButton)
      TextButton.icon(
        onPressed: () {
          Get.back();
          Get.toNamed(RoutePath.cfVerify);
        },
        icon: const Icon(Icons.verified_user_outlined),
        label: Text("go_to_verify".tr),
      ),
    if (showLoginButton)
      TextButton.icon(
        onPressed: () {
          Get.back();
          Get.toNamed(RoutePath.login);
        },
        icon: const Icon(Icons.login),
        label: Text("go_to_login".tr),
      ),
    ...actions,
  ];

  return Get.dialog(AlertDialog(title: Text("error".tr), content: content, actions: dialogActions));
}

//参考https://pub.dev/packages/floating_snackbar
void showSnackBar({
  required String message, // The message to display in the SnackBar
  required BuildContext context, // The BuildContext to show the SnackBar within
  Duration? duration, // Optional: Duration for which the SnackBar is displayed
  TextStyle? textStyle, // Optional: Text style for the message text
}) {
  // Create a SnackBar widget with specified properties
  var snack = SnackBar(
    margin: const EdgeInsets.symmetric(vertical: 20, horizontal: 10), // Set margin around the SnackBar
    duration: duration ?? const Duration(milliseconds: 4000), // Default duration if not provided
    content: Text(
      message, // Display the provided message text
      style: textStyle ?? TextStyle(), // Apply provided or default text style
    ),
  );

  // Hide any currently displayed SnackBar
  ScaffoldMessenger.of(context).hideCurrentSnackBar();

  // Show the created SnackBar
  ScaffoldMessenger.of(context).showSnackBar(snack);
}

bool isSpecificMessage(String msg) =>
    isCloudflareChallengeMessage(msg) ||
    isCloudflare403Message(msg) ||
    isRateLimitMessage(msg) ||
    isServiceUnavailableMessage(msg) ||
    isLoginRequiredMessage(msg);
