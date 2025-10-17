import { createListenerMiddleware } from '@reduxjs/toolkit'
import { loginUser, registerUser } from '../features/auth/authSlice'
import { addNotification } from '../features/ui/uiSlice'

export const apiMiddleware = createListenerMiddleware()

// Listen for successful login/register and show notification
apiMiddleware.startListening({
  actionCreator: loginUser.fulfilled,
  effect: async (action, listenerApi) => {
    listenerApi.dispatch(addNotification({
      type: 'success',
      message: 'Successfully logged in!'
    }))
  },
})

apiMiddleware.startListening({
  actionCreator: registerUser.fulfilled,
  effect: async (action, listenerApi) => {
    listenerApi.dispatch(addNotification({
      type: 'success',
      message: 'Account created successfully!'
    }))
  },
})

// Listen for auth errors and show notifications
apiMiddleware.startListening({
  actionCreator: loginUser.rejected,
  effect: async (action, listenerApi) => {
    listenerApi.dispatch(addNotification({
      type: 'error',
      message: action.payload as string || 'Login failed'
    }))
  },
})

apiMiddleware.startListening({
  actionCreator: registerUser.rejected,
  effect: async (action, listenerApi) => {
    listenerApi.dispatch(addNotification({
      type: 'error',
      message: action.payload as string || 'Registration failed'
    }))
  },
})