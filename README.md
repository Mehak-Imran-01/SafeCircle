# SafeCircle — Your Personal Safety Companion

**Your Safety. Your Circle. Your Peace of Mind.**

SafeCircle is a personal safety mobile application designed to help users stay connected with trusted contacts during emergencies and everyday journeys. It provides SOS alerts, emergency location sharing, and Safe Journey monitoring to make it easier to ask for help and keep loved ones informed.

## About the Project

In an emergency, reaching someone quickly and sharing your location can be difficult. SafeCircle addresses this challenge by connecting users with their trusted contacts through a simple mobile application.

Users can trigger an SOS alert, notify their trusted contacts, share their emergency location, and create journeys so their contacts can stay informed about their travel progress.

## Key Features

### 1. SOS Emergency Alerts
- Trigger an SOS alert when help is needed.
- Notify registered trusted contacts through Firebase Cloud Messaging (FCM).
- Send emergency location information with the alert.
- Cancel or resolve an active emergency.
- View emergency details and status.

### 2. Trusted Contacts
- Add and manage trusted contacts.
- Connect with people who should receive emergency notifications.
- Keep important contacts accessible within the application.

### 3. Emergency Location Sharing
- Share emergency coordinates with trusted contacts.
- View the reported emergency location on an in-app map.
- Open emergency details directly from a notification.

### 4. Safe Journey
- Create a journey by selecting a destination on the map.
- Set an estimated arrival time.
- Monitor an active journey and its ETA.
- Use the **I Am Safe** check-in to confirm safety.
- Complete or cancel a journey.
- Monitor overdue journeys.

### 5. Activity History
- Review previous emergency activity.
- Keep track of journey and emergency statuses.

## How It Works

**SOS Emergency Flow**

1. The user triggers an SOS alert.
2. SafeCircle records the emergency and its location.
3. The backend sends a push notification to the user's trusted contacts.
4. A trusted contact receives the notification.
5. The contact opens the emergency details and views the reported location on the map.

**Safe Journey Flow**

1. The user selects a destination.
2. The user starts a Safe Journey with an estimated arrival time.
3. The application displays the active journey and ETA.
4. The user checks in using **I Am Safe** or completes/cancels the journey.
5. The backend monitors active journeys and identifies overdue journeys.

## Technology Stack

| Component | Technologies |
|---|---|
| Mobile Application | Flutter, Dart |
| Backend | Python, FastAPI |
| Database | PostgreSQL (Neon) |
| ORM | SQLAlchemy |
| Database Migrations | Alembic |
| Authentication | JWT, Argon2 |
| Push Notifications | Firebase Cloud Messaging |
| Maps | Flutter Map, OpenStreetMap |
| API Documentation | Swagger / OpenAPI |

## Project Architecture

SafeCircle follows a client-server architecture.

- **Flutter Mobile App:** Provides the user interface, authentication, location features, emergency alerts, and journey management.
- **FastAPI Backend:** Handles authentication, trusted contacts, emergency operations, journey monitoring, and notification workflows.
- **PostgreSQL Database:** Stores application data, including users, contacts, emergencies, and journeys.
- **Firebase Cloud Messaging:** Delivers push notifications to trusted contacts.
- **OpenStreetMap:** Provides map visualization within the application.

## Getting Started

Follow these steps to run SafeCircle locally.

### Prerequisites

Make sure you have installed:

- Flutter SDK
- Dart SDK
- Python 3.11+
- PostgreSQL database (or a Neon PostgreSQL connection)
- Android Studio or Android SDK
- Firebase project with Cloud Messaging configured

### 1. Clone the Repository

```bash
git clone <YOUR_GITHUB_REPOSITORY_URL>
cd SafeCircle
```

### 2. Set Up the Backend

Open a terminal:

```powershell
cd backend

python -m venv .venv

.\.venv\Scripts\Activate.ps1

pip install -r requirements.txt
```

Configure your backend environment variables using the project's environment configuration. You will need a PostgreSQL database connection, a secure JWT secret, and the required Firebase credentials.

Run database migrations:

```powershell
alembic upgrade head
```

Start the FastAPI server:

```powershell
uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
```

Open the API documentation:

`http://127.0.0.1:8000/api/docs`

### 3. Set Up the Flutter Application

Open another terminal:

```powershell
cd frontend/mobile_app

flutter pub get
```

Connect an Android device or start an emulator, then run:

```powershell
flutter devices
flutter run
```

**Note:** For physical-device testing over USB, configure ADB port forwarding/reverse networking and ensure the app's API base URL points to the reachable backend address.

### 4. Firebase Configuration

SafeCircle uses Firebase Cloud Messaging for emergency notifications.

To configure it:

1. Create or open a Firebase project.
2. Register the Android application using the package name `com.safecircle.app`.
3. Configure Firebase for the Flutter application.
4. Set up Firebase Admin credentials for the backend.
5. Configure the required Firebase credentials path in the backend environment.

**Security:** Never commit Firebase service-account credentials, private keys, database passwords, JWT secrets, or other sensitive configuration files to GitHub.

## Future Improvements

Potential future enhancements include:

- More accurate destination search and geocoding.
- Improved background location monitoring.
- Additional emergency communication options.
- Enhanced map and journey experience.
- AI-assisted safety features in a future version.


**SafeCircle — Your Safety. Your Circle. Your Peace of Mind.**
