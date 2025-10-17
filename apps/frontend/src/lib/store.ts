import { configureStore } from '@reduxjs/toolkit'
import { authSlice } from './features/auth/authSlice'
import { uiSlice } from './features/ui/uiSlice'
import { apiMiddleware } from './middleware/apiMiddleware'
import { loadState, saveState } from './utils/localStorage'

export const store = configureStore({
  reducer: {
    auth: authSlice.reducer,
    ui: uiSlice.reducer,
  },
  middleware: (getDefaultMiddleware) =>
    getDefaultMiddleware({
      serializableCheck: {
        ignoredActions: ['persist/PERSIST', 'persist/REHYDRATE'],
      },
    }).concat(apiMiddleware.middleware),
})

// Load and apply persisted state after store creation
const persistedState = loadState()
if (persistedState) {
  if (persistedState.auth) {
    store.dispatch({ type: 'auth/setCredentials', payload: persistedState.auth })
  }
  if (persistedState.ui) {
    if (persistedState.ui.theme) {
      store.dispatch({ type: 'ui/setTheme', payload: persistedState.ui.theme })
    }
    if (typeof persistedState.ui.sidebarOpen === 'boolean') {
      store.dispatch({ type: 'ui/setSidebarOpen', payload: persistedState.ui.sidebarOpen })
    }
  }
}

export type RootState = ReturnType<typeof store.getState>
export type AppDispatch = typeof store.dispatch

// Subscribe to store changes and save to localStorage
// This is done after type definitions to avoid circular reference
store.subscribe(() => {
  saveState(store.getState())
})