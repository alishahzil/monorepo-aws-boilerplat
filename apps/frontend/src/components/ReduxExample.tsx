'use client'

import { useAppDispatch, useAppSelector } from '@/lib/hooks'
import { toggleSidebar, setTheme, addNotification } from '@/lib/features/ui/uiSlice'
import { loginUser, clearError } from '@/lib/features/auth/authSlice'

export function ReduxExample() {
  const dispatch = useAppDispatch()
  const { sidebarOpen, theme, notifications } = useAppSelector((state) => state.ui)
  const { user, isLoading, error } = useAppSelector((state) => state.auth)

  const handleLogin = () => {
    dispatch(loginUser({ email: 'test@example.com', password: 'password' }))
  }

  const handleAddNotification = () => {
    dispatch(addNotification({
      type: 'success',
      message: 'This is a test notification!'
    }))
  }

  return (
    <div className="p-6 max-w-md mx-auto bg-white rounded-lg shadow-md">
      <h2 className="text-2xl font-bold mb-4">Redux Example</h2>
      
      <div className="space-y-4">
        <div>
          <h3 className="font-semibold">UI State:</h3>
          <p>Sidebar: {sidebarOpen ? 'Open' : 'Closed'}</p>
          <p>Theme: {theme}</p>
          <p>Notifications: {notifications.length}</p>
        </div>

        <div>
          <h3 className="font-semibold">Auth State:</h3>
          <p>User: {user ? user.email : 'Not logged in'}</p>
          <p>Loading: {isLoading ? 'Yes' : 'No'}</p>
          {error && <p className="text-red-500">Error: {error}</p>}
        </div>

        <div className="space-y-2">
          <button
            onClick={() => dispatch(toggleSidebar())}
            className="w-full px-4 py-2 bg-blue-500 text-white rounded hover:bg-blue-600"
          >
            Toggle Sidebar
          </button>
          
          <button
            onClick={() => dispatch(setTheme(theme === 'light' ? 'dark' : 'light'))}
            className="w-full px-4 py-2 bg-gray-500 text-white rounded hover:bg-gray-600"
          >
            Toggle Theme
          </button>
          
          <button
            onClick={handleAddNotification}
            className="w-full px-4 py-2 bg-green-500 text-white rounded hover:bg-green-600"
          >
            Add Notification
          </button>
          
          <button
            onClick={handleLogin}
            className="w-full px-4 py-2 bg-purple-500 text-white rounded hover:bg-purple-600"
            disabled={isLoading}
          >
            {isLoading ? 'Logging in...' : 'Test Login'}
          </button>
          
          {error && (
            <button
              onClick={() => dispatch(clearError())}
              className="w-full px-4 py-2 bg-red-500 text-white rounded hover:bg-red-600"
            >
              Clear Error
            </button>
          )}
        </div>
      </div>
    </div>
  )
}