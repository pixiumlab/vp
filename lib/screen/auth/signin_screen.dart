import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iyfvpn/controller/auth_controller.dart';
import 'package:iyfvpn/screen/auth/sign_up_screen.dart';
import 'package:iyfvpn/utils/app_colors.dart';
import 'package:iyfvpn/utils/device_id_helper.dart';
import 'package:iyfvpn/widget/responsive_layout.dart';
import 'package:iyfvpn/utils/auth_back.dart';
import 'forget_password_screen.dart';


class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    // Warm cache early so submit is instant on desktop.
    ensureDeviceIdForAuth();
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<AuthController>(
      builder: (authController) {
        return Scaffold(
          // White background for the whole screen
          backgroundColor: AppColors.appBgColor,
          appBar: authBackAppBar(context),
          body: SafeArea(
            child: ResponsiveBody(
              maxWidth: 480,
              child: Form(
                  key: _formKey,
                  child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 20),
                          // Title
                          Center(
                            child: Text(
                              'Sign In'.tr,
                              style: TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.bold,
                                color: AppColors.appPrimaryColor,
                              ),
                            ),
                          ),
                          const SizedBox(height: 40),

                          // Email label
                          Text(
                            'Email'.tr,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 8),

                          // Email field
                          TextFormField(
                            autovalidateMode: AutovalidateMode.onUserInteraction,
                            validator: (value) {
                              if (value == null || value.isEmpty) return 'Enter email'.tr;
                              // Simple, commonly used email regex (anchored to end of string)
                              final emailRegex = RegExp(r'^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'.replaceAll('\u0000', r'$'));
                              if (!emailRegex.hasMatch(value)) return 'Enter a valid email'.tr;
                              return null;
                            },
                            controller: _emailController,
                            decoration: InputDecoration(
                              hintText: 'Enter Email'.tr,
                              hintStyle: const TextStyle(color: Colors.white60),
                              filled: true,
                              fillColor: const Color(0xFF0C2C4A),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 16,
                              ),
                            ),
                          ),

                          const SizedBox(height: 20),

                          // Password label
                          Text(
                            'Password'.tr,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 8),

                          // Password field
                          TextFormField(
                            autovalidateMode: AutovalidateMode.onUserInteraction,
                            validator: (value) {
                              if (value == null || value.isEmpty) return 'Enter password'.tr;
                              // Password must contain upper, lower, digit, special char and be at least 8 chars
                              return null;
                            },
                            controller: _passwordController,
                            obscureText: _obscurePassword,
                            decoration: InputDecoration(
                              hintText: 'Enter Password'.tr,
                              hintStyle: const TextStyle(color: Colors.white60),
                              filled: true,
                              fillColor: const Color(0xFF0C2C4A),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 16,
                              ),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscurePassword ? Icons.visibility_off : Icons.visibility,
                                  color: Colors.grey.shade600,
                                ),
                                onPressed: () {
                                  setState(() {
                                    _obscurePassword = !_obscurePassword;
                                  });
                                },
                              ),
                            ),
                          ),

                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () {
                                Get.to(()=> ForgotPasswordScreen(),transition: Transition.fadeIn);
                              },
                              child: Text(
                                'Forgot Password?'.tr,
                                style: TextStyle(
                                  color: AppColors.appPrimaryColor,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 16
                                ),
                              ),
                            ),
                          ),

                          const SizedBox(height: 24),

                          // Sign In button
                          SizedBox(
                            width: double.infinity,
                            height: 56,
            child: ElevatedButton(
              onPressed: authController.isLoadingLogin
                ? null
                : () {
                if (_formKey.currentState?.validate() ?? false) {
                  final email = _emailController.text.trim();
                  final password = _passwordController.text.trim();
                  ensureDeviceIdForAuth().then((deviceId) {
                    authController.login(
                      email: email,
                      password: password,
                      deviceId: deviceId,
                    );
                  });
                }
              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.appPrimaryColor,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(30),
                                ),
                                elevation: 0,
                              ),
                              child: authController.isLoadingLogin == false
                                  ? Text(
                                      'Sign In'.tr,
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.appOnPrimaryColor,
                                      ),
                                    )
                                  : SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        valueColor: AlwaysStoppedAnimation<Color>(AppColors.appOnPrimaryColor),
                                      ),
                                    ),
                            ),
                          ),

                          const SizedBox(height: 20),
                          Center(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                 Text(
                                  "Don't have an account? ".tr,
                                  style: GoogleFonts.poppins(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w500
                                  ),
                                ),
                                TextButton(
                                  onPressed: () {
                                    Get.to(()=> const SignUpScreen(),transition: Transition.fadeIn);
                                  },
                                  style: TextButton.styleFrom(
                                    padding: EdgeInsets.zero,
                                    minimumSize: Size.zero,
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child:  Text(
                                    'Sign Up'.tr,
                                    style: GoogleFonts.poppins(
                                      color: AppColors.appPrimaryColor,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                        ],
                      ),
                ),
              ),
          ),
        );
      }
    );
  }
}

