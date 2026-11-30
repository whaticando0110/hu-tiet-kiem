import 'package:flutter/material.dart';

import 'account_session.dart';

typedef AccountChoice = ({AccountSession? session});

Future<AccountChoice?> showAccountSheet(
  BuildContext context,
  AccountApi api,
  AccountSession? session,
) => showModalBottomSheet<AccountChoice>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _AccountSheet(api: api, session: session),
);

class _AccountSheet extends StatefulWidget {
  const _AccountSheet({required this.api, required this.session});

  final AccountApi api;
  final AccountSession? session;

  @override
  State<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<_AccountSheet> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  late final _name = TextEditingController(text: widget.session?.user.name);
  bool _register = false;
  bool _saving = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final existing = widget.session;
      final updated = existing == null
          ? await widget.api.signIn(
              _email.text.trim(),
              _password.text,
              name: _register ? _name.text.trim() : null,
            )
          : await widget.api.rename(existing, _name.text.trim());
      if (mounted) Navigator.pop<AccountChoice>(context, (session: updated));
    } on AccountFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Không đọc được phiên tài khoản. Vui lòng thử lại.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final title = session != null
        ? 'Tài khoản'
        : (_register ? 'Tạo tài khoản' : 'Đăng nhập');
    return PopScope(
      canPop: !_saving,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: Form(
              key: _form,
              child: AutofillGroup(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      session != null ? session.user.email : 'Mỗi tài khoản có ví và hũ riêng trên thiết bị. Dữ liệu ví khách vẫn có thể mở từ chế độ khách.',
                    ),
                    const SizedBox(height: 16),
                    if (_register || session != null) ...[
                      TextFormField(
                        controller: _name,
                        enabled: !_saving,
                        maxLength: 60,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Tên hiển thị',
                        ),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Nhập tên hiển thị.'
                            : null,
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (session == null) ...[
                      TextFormField(
                        controller: _email,
                        enabled: !_saving,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(labelText: 'Email'),
                        validator: (value) => value?.contains('@') == true
                            ? null
                            : 'Nhập email hợp lệ.',
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        enabled: !_saving,
                        obscureText: _obscure,
                        autofillHints: [
                          _register
                              ? AutofillHints.newPassword
                              : AutofillHints.password,
                        ],
                        onFieldSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: 'Mật khẩu',
                          suffixIcon: IconButton(
                            tooltip: _obscure ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (value) => (value?.length ?? 0) < 8
                            ? 'Nhập ít nhất 8 ký tự.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (_error case final message?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          message,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    FilledButton(
                      onPressed: _saving ? null : _submit,
                      child: Text(
                        _saving
                            ? 'Đang xử lý…'
                            : (session == null ? title : 'Lưu tên hiển thị'),
                      ),
                    ),
                    if (session == null)
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => setState(() {
                                _register = !_register;
                                _error = null;
                              }),
                        child: Text(
                          _register
                              ? 'Đã có tài khoản? Đăng nhập'
                              : 'Chưa có tài khoản? Đăng ký',
                        ),
                      )
                    else
                      OutlinedButton.icon(
                        onPressed: _saving
                            ? null
                            : () => Navigator.pop<AccountChoice>(context, (
                                session: null,
                              )),
                        icon: const Icon(Icons.logout),
                        label: const Text('Đăng xuất'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
