# 💬 Himigo Chat

A real-time, cross-platform chat application built with **Flutter** and **Firebase**. Himigo supports friend requests, end-to-end style message encryption, 24-hour statuses, offline message caching, and a polished, animated UI.

![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.9-0175C2?logo=dart&logoColor=white)
![Firebase](https://img.shields.io/badge/Firebase-Auth%20%7C%20Firestore-FFCA28?logo=firebase&logoColor=black)
![Platforms](https://img.shields.io/badge/Platforms-Android%20%7C%20iOS-3DDC84)

---

## 📸 Screenshots

<!-- Replace each PASTE_POSTIMG_LINK_HERE with the direct image link from postimg.cc -->

| Splash | Login | Register |
| :---: | :---: | :---: |
| <img src="https://i.postimg.cc/76mTBgcS/Screenshot-i-Phone-18-Pro-01-12-2026-at-4-50-46-PM.png" width="220" alt="Splash screen"/> | <img src="https://i.postimg.cc/76mTBgc3/Screenshot-i-Phone-18-Pro-01-12-2026-at-4-50-35-PM.png" width="220" alt="Login screen"/> | <img src="https://i.postimg.cc/xCtbsK7G/Screenshot-i-Phone-18-Pro-01-12-2026-at-4-51-55-PM.png" width="220" alt="Register screen"/> |

| Home / Chats | Chat | Friends |
| :---: | :---: | :---: |
| <img src="https://i.postimg.cc/FRjT1nYs/Screenshot-i-Phone-18-Pro-01-12-2026-at-4-40-49-PM.png" width="220" alt="Home screen"/> | <img src="https://i.postimg.cc/ZRrw0DWY/Screenshot-i-Phone-18-Pro-01-12-2026-at-4-40-59-PM.png" width="220" alt="Chat screen"/> | <img src="https://i.postimg.cc/XJwsXDrJ/Screenshot-i-Phone-18-Pro-01-12-2026-at-4-41-04-PM.png" width="220" alt="Friends screen"/> |

| Status Upload | Avatar Selection |
| :---: | :---: |
| <img src="https://i.postimg.cc/hvcpmbmP/Screenshot-i-Phone-18-Pro-01-12-2026-at-4-41-16-PM.png" width="220" alt="Status upload"/> | <img src="https://i.postimg.cc/FRjT1nYd/Screenshot-i-Phone-18-Pro-01-12-2026-at-4-41-22-PM.png" width="220" alt="Avatar selector"/> |

### 🎥 Demo

[![Demo video](PASTE_POSTIMG_LINK_HERE)](PASTE_DEMO_VIDEO_LINK_HERE)

---

## ✨ Features

- 🔐 **Authentication** – Email/password sign-up and login with Firebase Auth
- 👥 **Friend system** – Send, accept, reject and cancel friend requests
- 💬 **Real-time messaging** – Instant delivery powered by Cloud Firestore streams
- ✅ **Read receipts** – Message read/unread state tracking
- 🔒 **Message encryption** – Message content encrypted on-device before being stored (`encrypt` package)
- 📴 **Offline cache** – Fast loading and offline access via Hive local storage
- 🕒 **Statuses** – Upload image statuses and see who viewed them
- 😀 **Emoji picker** and 🖼️ **image sharing**
- 🧑‍🎨 **Avatar selection** – Pick from built-in avatars on onboarding
- 🎞️ **Animated UI** – Lottie-style animated splash and a custom theme with Google Fonts
- 🛡️ **Secure backend** – Hardened Firestore security rules (default-deny, per-user access checks)

---

## 🧰 Tech Stack

| Area | Technology |
| --- | --- |
| Framework | Flutter, Dart |
| Backend | Firebase Authentication, Cloud Firestore |
| Local storage | Hive, Shared Preferences |
| Security | `encrypt` (AES), Firestore Security Rules |
| UI | Material 3, Google Fonts, Flutter SVG, Emoji Picker |
| Media | Image Picker |

---

## 🏗️ Architecture

The project follows a clean, layered structure that separates UI, domain models and data services:

```
lib/
├── core/
│   ├── constants/      # App-wide strings
│   └── theme/          # App theme
├── data/
│   └── services/       # Auth, chat, friends, status, encryption, caching
├── domain/
│   └── models/         # Message, Status, FriendRequest
├── presentation/
│   ├── pages/          # Screens (splash, login, home, chat, status...)
│   └── widgets/        # Reusable widgets
└── main.dart
```

---

## 🚀 Getting Started

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) (Dart ≥ 3.9)
- A Firebase project (free Spark plan is enough)
- [FlutterFire CLI](https://firebase.flutter.dev/docs/cli/)

### 1. Clone and install

```bash
git clone https://github.com/<your-username>/himigo_chat_app.git
cd himigo_chat_app
flutter pub get
```

### 2. Configure Firebase

> ⚠️ Firebase credentials are **not** included in this repository.

1. Create a project in the [Firebase Console](https://console.firebase.google.com/) and enable **Authentication (Email/Password)** and **Cloud Firestore**.
2. Generate your own config using the FlutterFire CLI:
   ```bash
   dart pub global activate flutterfire_cli
   flutterfire configure
   ```
   This creates `lib/firebase_options.dart`, `android/app/google-services.json` and `ios/Runner/GoogleService-Info.plist`.
   
   Alternatively, copy the provided templates and fill in your values:
   - `lib/firebase_options.dart.example` → `lib/firebase_options.dart`
   - `android/app/google-services.json.example` → `android/app/google-services.json`
   - `ios/Runner/GoogleService-Info.plist.example` → `ios/Runner/GoogleService-Info.plist`
3. Deploy the included security rules:
   ```bash
   firebase deploy --only firestore:rules
   ```

### 3. Run

```bash
flutter run
```

---

## 🔮 Roadmap

- [ ] Push notifications (FCM)
- [ ] Group chats
- [ ] Voice messages
- [ ] Dark mode
- [ ] Unit and widget test coverage

---

## 👨‍💻 About Me

Hi, I'm **YOUR NAME** – a Flutter developer passionate about building polished, production-quality mobile apps. I'm currently **open to new opportunities**.

- 📧 Email: your.email@example.com
- 💼 LinkedIn: [linkedin.com/in/your-profile](https://linkedin.com/in/your-profile)
- 🐙 GitHub: [github.com/your-username](https://github.com/your-username)
- 🌐 Portfolio: [your-portfolio.com](https://your-portfolio.com)

---

## 📄 License

This project is licensed under the MIT License – see the `LICENSE` file for details.
