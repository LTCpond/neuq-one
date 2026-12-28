import '../core/network/data_failure.dart';

import 'package:material_ui/material_ui.dart';

import '../core/auth/neuq_login_protocol.dart';
import '../core/auth/school_auth.dart';
import '../core/network/official_browser.dart';
import '../core/theme/app_theme.dart';
import 'login_motion.dart';

class SchoolLoginForm extends StatefulWidget {
  const SchoolLoginForm({
    super.key,
    required this.canRememberPassword,
    required this.onSubmit,
    this.canSubmit = true,
    this.initialFailure,
    this.standalone = false,
    this.compact = false,
  });

  final bool canRememberPassword;
  final bool canSubmit;
  final SchoolRequestFailure? initialFailure;
  final bool standalone;
  final bool compact;
  final Future<void> Function(
    NeuqCredentials credentials,
    bool rememberPassword,
  )
  onSubmit;

  @override
  State<SchoolLoginForm> createState() => _SchoolLoginFormState();
}

class _SchoolLoginFormState extends State<SchoolLoginForm> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _usernameFocus = FocusNode();
  final _passwordFocus = FocusNode();
  Object? _failure;
  bool _rememberPassword = false;
  bool _submitting = false;
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    _failure = widget.initialFailure;
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || !widget.canSubmit || !_form.currentState!.validate()) {
      return;
    }
    final credentials = NeuqCredentials(_username.text.trim(), _password.text);
    final rememberPassword = widget.canRememberPassword && _rememberPassword;
    FocusScope.of(context).unfocus();
    _password.clear();
    setState(() {
      _submitting = true;
      _failure = null;
      _obscurePassword = true;
    });
    try {
      await widget.onSubmit(credentials, rememberPassword);
    } on SchoolRequestFailure catch (error) {
      if (mounted) setState(() => _failure = error);
    } catch (error) {
      if (mounted) setState(() => _failure = DataFailure.of(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  InputDecoration _fieldDecoration({
    required String label,
    required FocusNode focus,
    required IconData icon,
    Widget? suffix,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: color),
    );

    return InputDecoration(
      labelText: label,
      fillColor: colors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      enabledBorder: border(colors.outlineVariant),
      focusedBorder: border(colors.primary),
      errorBorder: border(colors.error),
      focusedErrorBorder: border(colors.error),
      errorMaxLines: 2,
      prefixIcon: _LoginFieldIcon(focus: focus, icon: icon),
      suffixIcon: suffix,
    );
  }

  Widget _passwordToggle(Duration duration, LoginPalette palette) {
    return IconButton(
      onPressed: _submitting
          ? null
          : () => setState(() => _obscurePassword = !_obscurePassword),
      tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
      color: palette.icon,
      visualDensity: VisualDensity.compact,
      icon: AnimatedSwitcher(
        duration: duration,
        child: Icon(
          _obscurePassword
              ? Icons.visibility_outlined
              : Icons.visibility_off_outlined,
          key: ValueKey(_obscurePassword),
          size: 20,
        ),
      ),
    );
  }

  InputDecoration _standaloneFieldDecoration(
    LoginPalette palette, {
    Widget? suffix,
  }) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: color),
    );

    return InputDecoration(
      filled: true,
      fillColor: palette.fieldFill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: border(palette.fieldBorder),
      enabledBorder: border(palette.fieldBorder),
      focusedBorder: border(palette.focusBorder),
      disabledBorder: border(palette.fieldBorder),
      errorBorder: border(Theme.of(context).colorScheme.error),
      focusedErrorBorder: border(Theme.of(context).colorScheme.error),
      errorMaxLines: 2,
      errorStyle: const TextStyle(fontSize: 12, height: 1.35),
      suffixIconConstraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      suffixIcon: suffix,
    );
  }

  Widget _standaloneField({
    required LoginPalette palette,
    required String label,
    required TextEditingController controller,
    required FocusNode focusNode,
    required String? Function(String?) validator,
    required TextInputAction textInputAction,
    TextInputType? keyboardType,
    bool obscureText = false,
    bool readOnly = false,
    Widget? suffix,
    void Function(String)? onFieldSubmitted,
    Iterable<String>? autofillHints,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: EdgeInsets.only(left: 2, bottom: widget.compact ? 6 : 8),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: palette.label,
          ),
        ),
      ),
      Semantics(
        label: label,
        child: TextFormField(
          controller: controller,
          focusNode: focusNode,
          readOnly: readOnly,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          obscureText: obscureText,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          autofillHints: autofillHints,
          style: TextStyle(fontSize: 16, color: palette.fieldText),
          cursorColor: palette.fieldText,
          textAlignVertical: TextAlignVertical.center,
          decoration: _standaloneFieldDecoration(palette, suffix: suffix),
          validator: validator,
          onFieldSubmitted: onFieldSubmitted,
        ),
      ),
    ],
  );

  Widget _errorView(Object failure, ThemeData theme, LoginPalette palette) =>
      Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                failure is SchoolRequestFailure
                    ? failure.message
                    : DataFailure.of(failure).label,
                style: TextStyle(
                  color: theme.colorScheme.error,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
            ),
            if (failure is SchoolRequestFailure &&
                failure.requiresOfficialLogin)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () =>
                      openOfficialPage(context, schoolWebEntry.toString()),
                  style: TextButton.styleFrom(
                    foregroundColor: palette.link,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('在系统浏览器打开教务'),
                ),
              ),
          ],
        ),
      );

  Widget _standaloneForm(
    BuildContext context, {
    required LoginPalette palette,
    required Duration duration,
    required Widget? error,
  }) {
    final fieldGap = widget.compact ? 12.0 : 18.0;
    final rememberGap = widget.compact ? 4.0 : 8.0;
    final submitGap = widget.compact ? 16.0 : 22.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _standaloneField(
          palette: palette,
          label: '学号',
          controller: _username,
          focusNode: _usernameFocus,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.next,
          readOnly: _submitting,
          autofillHints: const [AutofillHints.username],
          validator: (value) =>
              schoolSubjectForStudentCode(value?.trim() ?? '') == null
              ? '请输入有效学号'
              : null,
        ),
        SizedBox(height: fieldGap),
        _standaloneField(
          palette: palette,
          label: '密码',
          controller: _password,
          focusNode: _passwordFocus,
          obscureText: _obscurePassword,
          textInputAction: TextInputAction.done,
          readOnly: _submitting,
          autofillHints: const [AutofillHints.password],
          suffix: _passwordToggle(duration, palette),
          validator: (value) => value == null || value.isEmpty ? '请输入密码' : null,
          onFieldSubmitted: (_) => _submit(),
        ),
        if (widget.canRememberPassword) ...[
          SizedBox(height: rememberGap),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            visualDensity: VisualDensity.compact,
            value: _rememberPassword,
            onChanged: _submitting
                ? null
                : (value) => setState(() => _rememberPassword = value ?? false),
            activeColor: palette.buttonBackground,
            checkColor: palette.buttonForeground,
            side: BorderSide(color: palette.fieldBorder, width: 1.5),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            title: Text(
              '在此设备记住密码',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: palette.title,
              ),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                '加密保存在本机，用于教务续登及学校远程访问服务按需认证。',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: palette.subtitle,
                ),
              ),
            ),
          ),
        ],
        SizedBox(height: submitGap),
        _LoginSubmitButton(
          submitting: _submitting,
          onPressed: widget.canSubmit && !_submitting ? _submit : null,
          duration: duration,
        ),
        if (duration != Duration.zero)
          AnimatedSize(
            duration: duration,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: error == null
                ? const SizedBox.shrink()
                : TweenAnimationBuilder<double>(
                    key: ValueKey(_failure),
                    duration: duration,
                    tween: Tween(begin: 0, end: 1),
                    builder: (context, opacity, child) =>
                        Opacity(opacity: opacity, child: child),
                    child: error,
                  ),
          )
        else
          ?error,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = LoginPalette.of(context);
    final duration = loginMotionDisabled(context)
        ? Duration.zero
        : const Duration(milliseconds: 160);
    final failure = _failure;
    final error = failure == null ? null : _errorView(failure, theme, palette);

    return PopScope(
      canPop: !_submitting,
      child: Form(
        key: _form,
        child: widget.standalone
            ? _standaloneForm(
                context,
                palette: palette,
                duration: duration,
                error: error,
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _username,
                    focusNode: _usernameFocus,
                    readOnly: _submitting,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    decoration: _fieldDecoration(
                      label: '学号',
                      focus: _usernameFocus,
                      icon: Icons.person_outline,
                    ),
                    validator: (value) =>
                        schoolSubjectForStudentCode(value?.trim() ?? '') == null
                        ? '请输入有效学号'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _password,
                    focusNode: _passwordFocus,
                    readOnly: _submitting,
                    obscureText: _obscurePassword,
                    autocorrect: false,
                    enableSuggestions: false,
                    enableIMEPersonalizedLearning: false,
                    textInputAction: TextInputAction.done,
                    decoration: _fieldDecoration(
                      label: '统一身份认证密码',
                      focus: _passwordFocus,
                      icon: Icons.lock_outline,
                    ),
                    validator: (value) =>
                        value == null || value.isEmpty ? '请输入密码' : null,
                    onFieldSubmitted: (_) => _submit(),
                  ),
                  if (widget.canRememberPassword)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _rememberPassword,
                      onChanged: _submitting
                          ? null
                          : (value) => setState(
                              () => _rememberPassword = value ?? false,
                            ),
                      title: const Text('在此设备记住密码'),
                      subtitle: const Text('加密保存在本机，用于教务续登及学校远程访问服务按需认证。'),
                    ),
                  const SizedBox(height: 16),
                  if (_submitting)
                    const LinearProgressIndicator()
                  else
                    FilledButton(
                      onPressed: widget.canSubmit ? _submit : null,
                      child: const Text('统一身份认证登录'),
                    ),
                  ?error,
                ],
              ),
      ),
    );
  }
}

class _LoginFieldIcon extends StatelessWidget {
  const _LoginFieldIcon({required this.focus, required this.icon});

  final FocusNode focus;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final duration = loginMotionDisabled(context)
        ? Duration.zero
        : const Duration(milliseconds: 167);
    return ListenableBuilder(
      listenable: focus,
      builder: (context, _) => TweenAnimationBuilder<Color?>(
        tween: ColorTween(
          end: focus.hasFocus ? colors.primary : colors.onSurfaceVariant,
        ),
        duration: duration,
        builder: (context, color, _) => Icon(icon, color: color, size: 20),
      ),
    );
  }
}

class _LoginSubmitButton extends StatefulWidget {
  const _LoginSubmitButton({
    required this.submitting,
    required this.onPressed,
    required this.duration,
  });

  final bool submitting;
  final VoidCallback? onPressed;
  final Duration duration;

  @override
  State<_LoginSubmitButton> createState() => _LoginSubmitButtonState();
}

class _LoginSubmitButtonState extends State<_LoginSubmitButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final palette = LoginPalette.of(context);
    return Listener(
      onPointerDown: (_) => _setPressed(widget.onPressed != null),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale:
            _pressed &&
                widget.onPressed != null &&
                widget.duration != Duration.zero
            ? .98
            : 1,
        duration: widget.duration,
        curve: Curves.easeOutCubic,
        child: SizedBox(
          height: 54,
          child: FilledButton(
            onPressed: widget.onPressed,
            style: FilledButton.styleFrom(
              backgroundColor: palette.buttonBackground,
              foregroundColor: palette.buttonForeground,
              disabledBackgroundColor: palette.buttonBackground,
              disabledForegroundColor: palette.buttonForeground,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Opacity(
                  opacity: widget.submitting ? 0 : 1,
                  child: const Text('登录', textAlign: TextAlign.center),
                ),
                if (widget.submitting)
                  Positioned.fill(
                    child: Center(
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          color: palette.buttonForeground,
                          strokeWidth: 2,
                          semanticsLabel: '正在登录',
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
