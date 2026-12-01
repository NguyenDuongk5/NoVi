import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/session.dart';

String _accountError(Object error) => error is ApiException
    ? error.message
    : 'Không thể kết nối máy chủ. Vui lòng thử lại.';

String? _requiredPassword(String? value, {bool newPassword = false}) {
  final password = value ?? '';
  if (password.isEmpty) return 'Vui lòng nhập mật khẩu.';
  if (password.length > 128 || (newPassword && password.length < 8)) {
    return newPassword
        ? 'Mật khẩu phải có từ 8 đến 128 ký tự.'
        : 'Mật khẩu không được vượt quá 128 ký tự.';
  }
  return null;
}

class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    required this.validator,
    this.enabled = true,
    this.textInputAction = TextInputAction.next,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final FormFieldValidator<String> validator;
  final bool enabled;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool visible = false;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: widget.controller,
    enabled: widget.enabled,
    obscureText: !visible,
    textInputAction: widget.textInputAction,
    autofillHints: const [AutofillHints.newPassword],
    validator: widget.validator,
    onFieldSubmitted: widget.onSubmitted,
    decoration: InputDecoration(
      labelText: widget.label,
      suffixIcon: IconButton(
        tooltip: visible ? 'Ẩn mật khẩu' : 'Hiện mật khẩu',
        onPressed: widget.enabled
            ? () => setState(() => visible = !visible)
            : null,
        icon: Icon(visible ? Icons.visibility_off : Icons.visibility),
      ),
    ),
  );
}

class ChangePasswordPage extends StatefulWidget {
  const ChangePasswordPage({super.key, required this.session});
  final Session session;

  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  final formKey = GlobalKey<FormState>();
  final current = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    current.dispose();
    password.dispose();
    confirm.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || !(formKey.currentState?.validate() ?? false)) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.session.changePassword(
        current.text,
        password.text,
        confirm.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Đổi mật khẩu thành công.')));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = _accountError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Đổi mật khẩu')),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PasswordField(
                key: const Key('change-current'),
                controller: current,
                label: 'Mật khẩu hiện tại',
                enabled: !busy,
                validator: _requiredPassword,
              ),
              const SizedBox(height: 14),
              PasswordField(
                key: const Key('change-new'),
                controller: password,
                label: 'Mật khẩu mới',
                enabled: !busy,
                validator: (v) => _requiredPassword(v, newPassword: true),
              ),
              const SizedBox(height: 14),
              PasswordField(
                key: const Key('change-confirm'),
                controller: confirm,
                label: 'Xác nhận mật khẩu mới',
                enabled: !busy,
                textInputAction: TextInputAction.done,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Vui lòng xác nhận mật khẩu mới.';
                  }
                  if (value != password.text) {
                    return 'Mật khẩu xác nhận không khớp.';
                  }
                  return null;
                },
                onSubmitted: (_) => submit(),
              ),
              if (error != null) ...[
                const SizedBox(height: 14),
                _InlineError(error!),
              ],
              const SizedBox(height: 20),
              FilledButton(
                key: const Key('change-submit'),
                onPressed: busy ? null : submit,
                child: busy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Đổi mật khẩu'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key, required this.session});
  final Session session;

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  final requestKey = GlobalKey<FormState>();
  final resetKey = GlobalKey<FormState>();
  final email = TextEditingController();
  final otp = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();
  bool otpRequested = false;
  bool busy = false;
  String? error;
  String? notice;

  @override
  void dispose() {
    email.dispose();
    otp.dispose();
    password.dispose();
    confirm.dispose();
    super.dispose();
  }

  String? validateEmail(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Vui lòng nhập email.';
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(text)) {
      return 'Email không đúng định dạng.';
    }
    return null;
  }

  Future<void> requestOtp() async {
    if (busy || !(requestKey.currentState?.validate() ?? false)) return;
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      await widget.session.requestPasswordReset(email.text.trim());
      if (!mounted) return;
      setState(() {
        otpRequested = true;
        notice =
            'Nếu email tồn tại, mã OTP đã được gửi. Mã có hiệu lực trong 10 phút.';
      });
    } catch (e) {
      if (mounted) setState(() => error = _accountError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> reset() async {
    if (busy || !(resetKey.currentState?.validate() ?? false)) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.session.resetPassword(
        email.text.trim(),
        otp.text,
        password.text,
        confirm.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Đặt lại mật khẩu thành công. Bạn có thể đăng nhập.'),
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = _accountError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Quên mật khẩu')),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Form(
              key: requestKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: TextFormField(
                key: const Key('forgot-email'),
                controller: email,
                enabled: !busy && !otpRequested,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                validator: validateEmail,
                onFieldSubmitted: (_) => requestOtp(),
                decoration: const InputDecoration(labelText: 'Email'),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              key: const Key('forgot-request'),
              onPressed: busy ? null : requestOtp,
              child: Text(otpRequested ? 'Gửi lại OTP' : 'Nhận mã OTP'),
            ),
            if (notice != null) ...[const SizedBox(height: 14), Text(notice!)],
            if (otpRequested) ...[
              const SizedBox(height: 24),
              Form(
                key: resetKey,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: Column(
                  children: [
                    TextFormField(
                      key: const Key('forgot-otp'),
                      controller: otp,
                      enabled: !busy,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      decoration: const InputDecoration(labelText: 'Mã OTP'),
                      validator: (value) =>
                          RegExp(r'^\d{6}$').hasMatch(value ?? '')
                          ? null
                          : 'OTP phải gồm đúng 6 chữ số.',
                    ),
                    const SizedBox(height: 14),
                    PasswordField(
                      key: const Key('forgot-password'),
                      controller: password,
                      label: 'Mật khẩu mới',
                      enabled: !busy,
                      validator: (v) => _requiredPassword(v, newPassword: true),
                    ),
                    const SizedBox(height: 14),
                    PasswordField(
                      key: const Key('forgot-confirm'),
                      controller: confirm,
                      label: 'Xác nhận mật khẩu mới',
                      enabled: !busy,
                      textInputAction: TextInputAction.done,
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Vui lòng xác nhận mật khẩu mới.';
                        }
                        return value == password.text
                            ? null
                            : 'Mật khẩu xác nhận không khớp.';
                      },
                      onSubmitted: (_) => reset(),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const Key('forgot-reset'),
                        onPressed: busy ? null : reset,
                        child: const Text('Đặt lại mật khẩu'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: 14),
              _InlineError(error!),
            ],
          ],
        ),
      ),
    ),
  );
}

class AvatarPage extends StatefulWidget {
  const AvatarPage({super.key, required this.session});
  final Session session;

  @override
  State<AvatarPage> createState() => _AvatarPageState();
}

class _AvatarPageState extends State<AvatarPage> {
  XFile? selected;
  Uint8List? previewBytes;
  bool busy = false;
  String? error;

  Future<void> choose() async {
    final result = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'Ảnh JPEG, PNG hoặc WebP',
          extensions: ['jpg', 'jpeg', 'png', 'webp'],
        ),
      ],
    );
    if (!mounted || result == null) return;
    final bytes = await result.readAsBytes();
    if (!mounted) return;
    setState(() {
      selected = result;
      previewBytes = bytes;
      error = null;
    });
  }

  Future<void> upload() async {
    if (busy || selected == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.session.uploadAvatar(selected!.path);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cập nhật ảnh đại diện thành công.')),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = _accountError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final oldAvatar = widget.session.user?.avatar;
    return Scaffold(
      appBar: AppBar(title: const Text('Ảnh đại diện')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: ClipOval(
              child: SizedBox.square(
                dimension: 160,
                child: previewBytes != null
                    ? Image.memory(
                        previewBytes!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.broken_image, size: 54),
                      )
                    : oldAvatar?.isNotEmpty == true
                    ? Image.network(oldAvatar!, fit: BoxFit.cover)
                    : const ColoredBox(
                        color: Color(0x22E9588D),
                        child: Icon(Icons.person, size: 72),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            key: const Key('avatar-choose'),
            onPressed: busy ? null : choose,
            icon: const Icon(Icons.image_outlined),
            label: const Text('Chọn ảnh'),
          ),
          if (selected != null) ...[
            TextButton(
              key: const Key('avatar-cancel-selection'),
              onPressed: busy
                  ? null
                  : () => setState(() {
                      selected = null;
                      previewBytes = null;
                    }),
              child: const Text('Hủy ảnh đã chọn'),
            ),
            FilledButton.icon(
              key: const Key('avatar-upload'),
              onPressed: busy ? null : upload,
              icon: busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_upload_outlined),
              label: const Text('Tải ảnh lên'),
            ),
          ],
          if (error != null) ...[
            const SizedBox(height: 14),
            _InlineError(error!),
          ],
          const SizedBox(height: 12),
          const Text(
            'Chấp nhận JPEG, PNG hoặc WebP. Dung lượng tối đa 2 MB.',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.errorContainer,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
    ),
  );
}
