# Redux Configuration

This directory contains the Redux setup for the Next.js frontend application using Redux Toolkit.

## Structure

```
lib/
├── store.ts                 # Main store configuration
├── hooks.ts                 # Typed Redux hooks
├── features/
│   ├── auth/
│   │   └── authSlice.ts    # Authentication state management
│   └── ui/
│       └── uiSlice.ts      # UI state management
├── middleware/
│   └── apiMiddleware.ts    # Custom middleware for API handling
├── providers/
│   └── ReduxProvider.tsx   # Redux provider component
└── utils/
    └── localStorage.ts     # State persistence utilities
```

## Usage

### 1. Using Redux Hooks

```tsx
import { useAppDispatch, useAppSelector } from '@/lib/hooks'

function MyComponent() {
  const dispatch = useAppDispatch()
  const user = useAppSelector((state) => state.auth.user)
  
  // Use dispatch and selector as needed
}
```

### 2. Auth Actions

```tsx
import { loginUser, registerUser, logoutUser } from '@/lib/features/auth/authSlice'

// Login
dispatch(loginUser({ email: 'user@example.com', password: 'password' }))

// Register
dispatch(registerUser({ email: 'user@example.com', password: 'password', name: 'User' }))

// Logout
dispatch(logoutUser())
```

### 3. UI Actions

```tsx
import { toggleSidebar, setTheme, addNotification } from '@/lib/features/ui/uiSlice'

// Toggle sidebar
dispatch(toggleSidebar())

// Set theme
dispatch(setTheme('dark'))

// Add notification
dispatch(addNotification({
  type: 'success',
  message: 'Operation completed!'
}))
```

## Features

- **Type Safety**: Full TypeScript support with typed hooks
- **Persistence**: Auth and UI state automatically saved to localStorage
- **Middleware**: Custom middleware for handling API responses and notifications
- **Async Actions**: Built-in support for async operations with loading states
- **Error Handling**: Centralized error handling with user notifications

## State Structure

### Auth State
- `user`: Current user information
- `token`: Authentication token
- `isLoading`: Loading state for auth operations
- `error`: Error messages from auth operations

### UI State
- `sidebarOpen`: Sidebar visibility state
- `theme`: Current theme (light/dark)
- `loading`: Global loading state
- `notifications`: Array of user notifications

## Installation

The required dependencies are already added to package.json:
- `@reduxjs/toolkit`: Modern Redux with less boilerplate
- `react-redux`: React bindings for Redux

Run `npm install` to install the dependencies.