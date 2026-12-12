import 'package:flutter/material.dart';

class GDriveIcon extends StatelessWidget {
  final double size;
  const GDriveIcon({super.key, this.size = 24.0});

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/icons/google_drive.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
    );
  }
}

class OneDriveIcon extends StatelessWidget {
  final double size;
  const OneDriveIcon({super.key, this.size = 24.0});

  @override
  Widget build(BuildContext context) {
    // OneDrive logo is effectively two overlapping clouds
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: size * 0.1,
            child: Icon(
              Icons.cloud,
              color: const Color(0xFF0078D4),
              size: size * 0.85,
            ),
          ),
          Positioned(
            right: 0,
            bottom: size * 0.1,
            child: Icon(
              Icons.cloud,
              color: const Color(0xFF2B88D8),
              size: size * 0.7,
            ),
          ),
        ],
      ),
    );
  }
}
