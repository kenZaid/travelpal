import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final FirebaseAuth _auth = FirebaseAuth.instance;

  final _nameController = TextEditingController();
  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  final _nameFormKey = GlobalKey<FormState>();
  final _passwordFormKey = GlobalKey<FormState>();

  String? _userId;

  bool _busy = false;
  bool _editingName = false;
  bool _changingPassword = false;

  bool _hideCurrentPassword = true;
  bool _hideNewPassword = true;
  bool _hideConfirmPassword = true;

  User? get _user {
    final user = _auth.currentUser;

    return user != null && user.uid == _userId ? user : null;
  }

  @override
  void initState() {
    super.initState();

    final user = _auth.currentUser;

    _userId = user?.uid;
    _nameController.text = user?.displayName ?? '';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();

    super.dispose();
  }

  // ============================================
  // MESSAGES
  // ============================================

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _authError(String code) {
    switch (code) {
      case 'wrong-password':
      case 'invalid-credential':
      case 'invalid-login-credentials':
        return 'Unable to verify your current password.';

      case 'weak-password':
        return 'Please choose a stronger password.';

      case 'requires-recent-login':
        return 'Please log in again before changing '
            'your account information.';

      case 'network-request-failed':
        return 'Unable to connect. Check your '
            'internet connection.';

      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';

      case 'user-disabled':
      case 'user-not-found':
      case 'user-token-expired':
      case 'invalid-user-token':
        return 'Your session is no longer valid. '
            'Please log in again.';

      default:
        return 'Unable to update your account. '
            'Please try again.';
    }
  }

  // ============================================
  // UPDATE DISPLAY NAME
  // ============================================

  Future<void> _saveName() async {
    if (_busy) return;

    if (!(_nameFormKey.currentState?.validate() ?? false)) {
      return;
    }

    final user = _user;

    if (user == null) {
      _showMessage('Please log in again.');
      return;
    }

    final name = _nameController.text.trim();

    FocusScope.of(context).unfocus();

    setState(() => _busy = true);

    try {
      await user.updateDisplayName(name);

      if (!mounted || _user == null) return;

      setState(() {
        _editingName = false;
      });

      _showMessage('Your name has been updated.');
    } on FirebaseAuthException catch (error) {
      _showMessage(_authError(error.code));
    } catch (_) {
      _showMessage('Unable to update your name.');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  // ============================================
  // PASSWORD MANAGEMENT
  // ============================================

  void _clearPasswords() {
    _currentPasswordController.clear();
    _newPasswordController.clear();
    _confirmPasswordController.clear();

    _hideCurrentPassword = true;
    _hideNewPassword = true;
    _hideConfirmPassword = true;
  }

  Future<void> _changePassword() async {
    if (_busy) return;

    if (!(_passwordFormKey.currentState?.validate() ?? false)) {
      return;
    }

    final user = _user;
    final email = user?.email;

    if (user == null || email == null) {
      _showMessage('Please log in again.');
      return;
    }

    final currentPassword = _currentPasswordController.text;

    final newPassword = _newPasswordController.text;

    if (currentPassword == newPassword) {
      _showMessage(
        'Choose a password different from '
        'your current password.',
      );
      return;
    }

    FocusScope.of(context).unfocus();

    setState(() => _busy = true);

    try {
      // Verify the current password before
      // performing a sensitive account operation.

      final credential = EmailAuthProvider.credential(
        email: email,
        password: currentPassword,
      );

      await user.reauthenticateWithCredential(credential);

      if (_user == null) {
        _showMessage('Your account session changed.');
        return;
      }

      await user.updatePassword(newPassword);

      if (!mounted || _user == null) return;

      setState(() {
        _clearPasswords();
        _changingPassword = false;
      });

      _showMessage('Your password has been changed successfully.');
    } on FirebaseAuthException catch (error) {
      _showMessage(_authError(error.code));
    } catch (_) {
      _showMessage('Unable to change your password.');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  // ============================================
  // DATE FORMATTING
  // ============================================

  String _formatDate(DateTime? date) {
    if (date == null) return 'Unavailable';

    final local = date.toLocal();

    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];

    return '${months[local.month - 1]} '
        '${local.day}, ${local.year}';
  }

  // ============================================
  // SECTION HEADING
  // ============================================

  Widget _sectionTitle(String title) {
    IconData icon;

    switch (title) {
      case 'Personal Information':
        icon = Icons.person_outline;
        break;
      case 'Account & Security':
        icon = Icons.shield_outlined;
        break;
      case 'Data & Privacy':
        icon = Icons.privacy_tip_outlined;
        break;
      default:
        icon = Icons.info_outline;
    }

    return Padding(
      padding: const EdgeInsets.only(top: 26, bottom: 12),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFFEAF4FF),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: AppColors.primaryBlue, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.primaryBlue,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileHeader(User user) {
    final rawName = user.displayName?.trim() ?? '';

    final name = rawName.isEmpty ? 'TravelPal Explorer' : rawName;

    final initial = name.characters.first.toUpperCase();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primaryBlue, Color(0xFF0D47A1)],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryBlue.withValues(alpha: 0.15),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.explore_outlined,
                color: AppColors.accentYellow,
                size: 20,
              ),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'YOUR TRAVELPAL ACCOUNT',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    letterSpacing: 1.1,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 24),

          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.35),
                width: 2,
              ),
            ),
            child: CircleAvatar(
              radius: 43,
              backgroundColor: AppColors.accentYellow,
              child: Text(
                initial,
                style: const TextStyle(
                  color: Color(0xFF173B65),
                  fontSize: 36,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),

          const SizedBox(height: 18),

          Text(
            name,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 8),

          Text(
            user.email ?? 'Email unavailable',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),

          const SizedBox(height: 18),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: user.emailVerified
                  ? const Color(0xFFE8F5E9)
                  : const Color(0xFFFFF3CD),
              borderRadius: BorderRadius.circular(30),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  user.emailVerified
                      ? Icons.verified_user_outlined
                      : Icons.info_outline,
                  color: user.emailVerified
                      ? const Color(0xFF237A3B)
                      : const Color(0xFF8A5800),
                  size: 18,
                ),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    user.emailVerified
                        ? 'Verified account'
                        : 'Email not verified',
                    style: TextStyle(
                      color: user.emailVerified
                          ? const Color(0xFF237A3B)
                          : const Color(0xFF8A5800),
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.calendar_month_outlined,
                  color: AppColors.accentYellow,
                  size: 25,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'EXPLORER SINCE',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        _formatDate(user.metadata.creationTime),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _profileIcon(IconData icon) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: const Color(0xFFEAF4FF),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: AppColors.primaryBlue, size: 21),
    );
  }

  Widget _buildNameEditor() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _nameFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _nameController,
              enabled: !_busy,
              maxLength: 80,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Full name',
                prefixIcon: Icon(Icons.person_outline),
                border: OutlineInputBorder(),
              ),
              validator: (value) {
                final name = value?.trim() ?? '';

                if (name.isEmpty) {
                  return 'Please enter your name.';
                }

                if (name.length > 80) {
                  return 'Name is too long.';
                }

                return null;
              },
            ),

            const SizedBox(height: 12),

            FilledButton(
              onPressed: _busy ? null : _saveName,
              child: const Text('Save Changes'),
            ),

            TextButton(
              onPressed: _busy
                  ? null
                  : () {
                      setState(() {
                        _nameController.text = _user?.displayName ?? '';

                        _editingName = false;
                      });
                    },
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================
  // PASSWORD FIELD
  // ============================================

  Widget _passwordField({
    required TextEditingController controller,
    required String label,
    required bool hidden,
    required VoidCallback toggle,
    required String? Function(String?) validator,
    required bool isNewPassword,
  }) {
    return TextFormField(
      controller: controller,
      enabled: !_busy,
      obscureText: hidden,
      autocorrect: false,
      enableSuggestions: false,
      autofillHints: [
        isNewPassword ? AutofillHints.newPassword : AutofillHints.password,
      ],
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.lock_outline),
        border: const OutlineInputBorder(),
        suffixIcon: IconButton(
          tooltip: hidden ? 'Show password' : 'Hide password',
          onPressed: _busy ? null : toggle,
          icon: Icon(
            hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          ),
        ),
      ),
      validator: validator,
    );
  }

  // ============================================
  // CHANGE PASSWORD FORM
  // ============================================

  Widget _buildPasswordEditor() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _passwordFormKey,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Verify your current password before '
                'setting a new one.',
              ),

              const SizedBox(height: 16),

              _passwordField(
                controller: _currentPasswordController,
                label: 'Current password',
                hidden: _hideCurrentPassword,
                isNewPassword: false,
                toggle: () {
                  setState(() {
                    _hideCurrentPassword = !_hideCurrentPassword;
                  });
                },
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Enter your current password.';
                  }

                  return null;
                },
              ),

              const SizedBox(height: 16),

              _passwordField(
                controller: _newPasswordController,
                label: 'New password',
                hidden: _hideNewPassword,
                isNewPassword: true,
                toggle: () {
                  setState(() {
                    _hideNewPassword = !_hideNewPassword;
                  });
                },
                validator: (value) {
                  if (value == null || value.length < 8) {
                    return 'Use at least 8 characters.';
                  }

                  return null;
                },
              ),

              const SizedBox(height: 16),

              _passwordField(
                controller: _confirmPasswordController,
                label: 'Confirm new password',
                hidden: _hideConfirmPassword,
                isNewPassword: true,
                toggle: () {
                  setState(() {
                    _hideConfirmPassword = !_hideConfirmPassword;
                  });
                },
                validator: (value) {
                  if (value != _newPasswordController.text) {
                    return 'Passwords do not match.';
                  }

                  return null;
                },
              ),

              const SizedBox(height: 16),

              FilledButton(
                onPressed: _busy ? null : _changePassword,
                child: const Text('Update Password'),
              ),

              TextButton(
                onPressed: _busy
                    ? null
                    : () {
                        setState(() {
                          _clearPasswords();
                          _changingPassword = false;
                        });
                      },
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ============================================
  // PROFILE USER INTERFACE
  // ============================================

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: _auth.userChanges(),
      builder: (context, snapshot) {
        final user = _user;

        if (user == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Profile')),
            body: const Center(
              child: Text('No active account. Please log in again.'),
            ),
          );
        }

        final supportsPassword = user.providerData.any(
          (provider) => provider.providerId == 'password',
        );

        return PopScope(
          canPop: !_busy,
          child: Scaffold(
            appBar: AppBar(
              title: const Row(
                children: [
                  Icon(Icons.person_outline, color: AppColors.accentYellow),
                  SizedBox(width: 10),
                  Text('My Profile'),
                ],
              ),
            ),
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 650),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_busy) ...[
                          const LinearProgressIndicator(),
                          const SizedBox(height: 12),
                        ],

                        _buildProfileHeader(user),

                        // ==========================
                        // PERSONAL INFORMATION
                        // ==========================
                        _sectionTitle('Personal Information'),

                        Card(
                          elevation: 0,
                          color: Colors.white,
                          margin: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(Radius.circular(18)),
                            side: BorderSide(color: Color(0xFFE1E7EF)),
                          ),
                          child: Column(
                            children: [
                              ListTile(
                                leading: _profileIcon(Icons.person_outline),
                                title: const Text('Full Name'),
                                subtitle: Text(
                                  user.displayName ?? 'Not provided',
                                ),
                                trailing: const Icon(Icons.edit_outlined),
                                onTap: _busy
                                    ? null
                                    : () {
                                        setState(() {
                                          _nameController.text =
                                              user.displayName ?? '';

                                          _editingName = !_editingName;

                                          _changingPassword = false;

                                          _clearPasswords();
                                        });
                                      },
                              ),

                              if (_editingName) _buildNameEditor(),

                              const Divider(height: 1),

                              ListTile(
                                leading: _profileIcon(Icons.email_outlined),
                                title: const Text('Email Address'),
                                subtitle: Text(user.email ?? 'Unavailable'),
                                trailing: const Icon(
                                  Icons.lock_outline,
                                  size: 18,
                                ),
                              ),

                              const Divider(height: 1),

                              ListTile(
                                leading: _profileIcon(Icons.calendar_today),
                                title: const Text('Member Since'),
                                subtitle: Text(
                                  _formatDate(user.metadata.creationTime),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // ==========================
                        // ACCOUNT SECURITY
                        // ==========================
                        _sectionTitle('Account & Security'),

                        Card(
                          elevation: 0,
                          color: Colors.white,
                          margin: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(Radius.circular(18)),
                            side: BorderSide(color: Color(0xFFE1E7EF)),
                          ),
                          child: Column(
                            children: [
                              ListTile(
                                leading: _profileIcon(
                                  Icons.verified_user_outlined,
                                ),
                                title: const Text('Email Verification'),
                                subtitle: Text(
                                  user.emailVerified
                                      ? 'Verified'
                                      : 'Not verified',
                                ),
                                trailing: Icon(
                                  user.emailVerified
                                      ? Icons.check_circle
                                      : Icons.info_outline,
                                  color: user.emailVerified
                                      ? Colors.green
                                      : Colors.orange,
                                ),
                              ),

                              if (supportsPassword) ...[
                                const Divider(height: 1),

                                ListTile(
                                  leading: _profileIcon(Icons.lock_outline),
                                  title: const Text('Change Password'),
                                  subtitle: const Text(
                                    'Update your account password',
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: _busy
                                      ? null
                                      : () {
                                          setState(() {
                                            _editingName = false;

                                            _clearPasswords();

                                            _changingPassword =
                                                !_changingPassword;
                                          });
                                        },
                                ),

                                if (_changingPassword) _buildPasswordEditor(),
                              ],
                            ],
                          ),
                        ),

                        // ==========================
                        // DATA AND PRIVACY
                        // ==========================
                        _sectionTitle('Data & Privacy'),

                        const Card(
                          elevation: 0,
                          color: Colors.white,
                          margin: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(Radius.circular(18)),
                            side: BorderSide(color: Color(0xFFE1E7EF)),
                          ),
                          child: Column(
                            children: [
                              ExpansionTile(
                                leading: Icon(
                                  Icons.location_on_outlined,
                                  color: AppColors.primaryBlue,
                                ),
                                title: Text('Location Information'),
                                childrenPadding: EdgeInsets.all(16),
                                children: [
                                  Text(
                                    'TravelPal uses location '
                                    'information for nearby '
                                    'discovery, route guidance, '
                                    'and trip arrival checks. '
                                    'Location permissions can '
                                    'be managed through your '
                                    'device or browser settings.',
                                  ),
                                ],
                              ),

                              Divider(height: 1),

                              ExpansionTile(
                                leading: Icon(
                                  Icons.privacy_tip_outlined,
                                  color: AppColors.primaryBlue,
                                ),
                                title: Text('Account and Local Data'),
                                childrenPadding: EdgeInsets.all(16),
                                children: [
                                  Text(
                                    'Account authentication '
                                    'uses Firebase. Saved '
                                    'itineraries and trip history '
                                    'are associated with your '
                                    'account. Some itinerary '
                                    'information may be stored '
                                    'locally for offline access. '
                                    'TravelPal attempts to clear '
                                    'account-specific local cache '
                                    'when you log out.',
                                  ),
                                ],
                              ),

                              Divider(height: 1),

                              ExpansionTile(
                                leading: Icon(
                                  Icons.route_outlined,
                                  color: AppColors.primaryBlue,
                                ),
                                title: Text('External Routing Services'),
                                childrenPadding: EdgeInsets.all(16),
                                children: [
                                  Text(
                                    'When routing is enabled, '
                                    'selected location coordinates '
                                    'may be sent to external '
                                    'routing services, including '
                                    'openrouteservice and OSRM. '
                                    'Routes and travel times are '
                                    'estimates and may not reflect '
                                    'current road conditions.',
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        // ==========================
                        // ABOUT
                        // ==========================
                        _sectionTitle('About'),

                        const Card(
                          elevation: 0,
                          color: Colors.white,
                          margin: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(Radius.circular(18)),
                            side: BorderSide(color: Color(0xFFE1E7EF)),
                          ),
                          child: ExpansionTile(
                            leading: Icon(
                              Icons.info_outline,
                              color: AppColors.primaryBlue,
                            ),
                            title: Text('About TravelPal'),
                            subtitle: Text('Muntinlupa City Travel Guide'),
                            childrenPadding: EdgeInsets.all(16),
                            children: [
                              Text(
                                'TravelPal is a mobile tourism '
                                'and commuting guide designed '
                                'to help users discover '
                                'destinations, explore nearby '
                                'places, plan itineraries, '
                                'and access transportation '
                                'and route information within '
                                'Muntinlupa City.',
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 28),

                        // ==========================
                        // LOGOUT REQUEST
                        // ==========================
                        OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () {
                                  Navigator.of(context).pop(true);
                                },
                          icon: const Icon(Icons.logout),
                          label: const Text('Log Out'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFB3261E),
                            backgroundColor: const Color(0xFFFFF1F0),
                            side: const BorderSide(color: Color(0xFFF0C7C3)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                        ),

                        const SizedBox(height: 20),

                        const Text(
                          'TravelPal - Your city. Your adventure.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
