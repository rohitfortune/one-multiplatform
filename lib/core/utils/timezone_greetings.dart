class TimezoneGreetings {
  /// Returns a translated greeting based on the current timezone offset in minutes.
  static String getGreeting() {
    final offsetMinutes = DateTime.now().timeZoneOffset.inMinutes;

    return getGreetingForOffset(offsetMinutes);
  }

  /// Returns a greeting mapped to the specific timezone offset in minutes.
  static String getGreetingForOffset(int offsetMinutes) {
    // Map of timezone offset in minutes to greeting
    // Covering entire world regions with prominent local greetings
    switch (offsetMinutes) {
      case -660: // UTC-11
        return 'Talofa'; // Samoa
      case -600: // UTC-10
        return 'Aloha'; // Hawaii
      case -540: // UTC-9
        return 'Hello'; // Alaska
      case -480: // UTC-8
        return 'Hello'; // Pacific Time
      case -420: // UTC-7
        return 'Hola'; // Mountain Time / Mexico
      case -360: // UTC-6
        return 'Hola'; // Central Time / LATAM
      case -300: // UTC-5
        return 'Hola'; // Eastern Time / Colombia / Peru
      case -240: // UTC-4
        return 'Hola'; // Caribbean / Chile
      case -210: // UTC-3:30
        return 'Hello'; // Newfoundland
      case -180: // UTC-3
        return 'Olá'; // Brazil / Argentina
      case -120: // UTC-2
        return 'Olá'; // Mid-Atlantic
      case -60: // UTC-1
        return 'Olá'; // Azores, Cape Verde
      case 0: // UTC 0
        return 'Hello'; // UK, Ireland, West Africa
      case 60: // UTC+1
        return 'Bonjour'; // Central European Time (France, Germany, Spain, etc.)
      case 120: // UTC+2
        return 'Merhaba'; // Eastern Europe, Turkey, Egypt, South Africa
      case 180: // UTC+3
        return 'Marhaba'; // Moscow, Saudi Arabia, East Africa
      case 210: // UTC+3:30
        return 'Salam'; // Iran
      case 240: // UTC+4
        return 'Marhaba'; // UAE, Oman
      case 270: // UTC+4:30
        return 'Salam'; // Afghanistan
      case 300: // UTC+5
        return 'Salam'; // Pakistan
      case 330: // UTC+5:30
        return 'Namaste'; // India
      case 345: // UTC+5:45
        return 'Namaste'; // Nepal
      case 360: // UTC+6
        return 'Salaam'; // Bangladesh
      case 390: // UTC+6:30
        return 'Mingalaba'; // Myanmar
      case 420: // UTC+7
        return 'Sawasdee'; // Thailand, Vietnam, Indonesia
      case 480: // UTC+8
        return 'Nǐ hǎo'; // China, Taiwan, Philippines, Malaysia, Western Australia
      case 540: // UTC+9
        return 'Konnichiwa'; // Japan, Korea
      case 570: // UTC+9:30
        return 'G\'day'; // Central Australia
      case 600: // UTC+10
        return 'G\'day'; // Eastern Australia
      case 660: // UTC+11
        return 'Bula'; // Fiji, Solomon Islands
      case 720: // UTC+12
        return 'Kia ora'; // New Zealand
      case 780: // UTC+13
        return 'Malo e lelei'; // Tonga
      case 840: // UTC+14
        return 'Mauri'; // Kiribati
      default:
        return 'Hello'; // Fallback for undefined offsets
    }
  }
}
