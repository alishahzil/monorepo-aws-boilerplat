'use client'

import React, { createContext, useContext, useState, useEffect } from 'react'
import { User } from '@monorepo/shared'
import { authApi } from '@/lib/api'
import Cookies from 'js-cookie'
import toast from 'react-hot-toast'

interface AuthContextType {
  user: User | null
  loading: boolean
  login: (email: string, password: string) => Promise<void>
  register: (email: string, password: string, firstName: string, lastName: string) => Promise<void>
  logout: () => void
  refreshToken: () => Promise<void>
}

const AuthContext = createContext<AuthContextType | undefined>(undefined)

export function AuthProvider({ children }: { children: React.ReactNode }) {
  const [user, setUser] = useState<User | null>(null)
  const [loading, setLoading] = useState(true)

  useEffect(() => {
    checkAuth()
  }, [])

  const checkAuth = async () => {
    try {
      const accessToken = Cookies.get('accessToken')
      if (!accessToken) {
        setLoading(false)
        return
      }

      const response = await authApi.getProfile()
      setUser(response.data.data)
    } catch (error) {
      // Try to refresh token
      try {
        await refreshToken()
      } catch (refreshError) {
        logout()
      }
    } finally {
      setLoading(false)
    }
  }

  const login = async (email: string, password: string) => {
    try {
      const response = await authApi.login(email, password)
      const { user: userData, tokens } = response.data.data

      Cookies.set('accessToken', tokens.accessToken, { expires: 1/96 }) // 15 minutes
      Cookies.set('refreshToken', tokens.refreshToken, { expires: 7 }) // 7 days

      setUser(userData)
      toast.success('Login successful!')
    } catch (error: any) {
      const message = error.response?.data?.error || 'Login failed'
      toast.error(message)
      throw error
    }
  }

  const register = async (email: string, password: string, firstName: string, lastName: string) => {
    try {
      await authApi.register(email, password, firstName, lastName)
      toast.success('Registration successful! Please check your email for verification.')
    } catch (error: any) {
      const message = error.response?.data?.error || 'Registration failed'
      toast.error(message)
      throw error
    }
  }

  const logout = () => {
    Cookies.remove('accessToken')
    Cookies.remove('refreshToken')
    setUser(null)
    toast.success('Logged out successfully')
  }

  const refreshToken = async () => {
    try {
      const refreshTokenValue = Cookies.get('refreshToken')
      if (!refreshTokenValue) {
        throw new Error('No refresh token')
      }

      const response = await authApi.refreshToken(refreshTokenValue)
      const tokens = response.data.data

      Cookies.set('accessToken', tokens.accessToken, { expires: 1/96 })
      Cookies.set('refreshToken', tokens.refreshToken, { expires: 7 })

      // Get user profile with new token
      const profileResponse = await authApi.getProfile()
      setUser(profileResponse.data.data)
    } catch (error) {
      logout()
      throw error
    }
  }

  return (
    <AuthContext.Provider value={{
      user,
      loading,
      login,
      register,
      logout,
      refreshToken
    }}>
      {children}
    </AuthContext.Provider>
  )
}

export function useAuth() {
  const context = useContext(AuthContext)
  if (context === undefined) {
    throw new Error('useAuth must be used within an AuthProvider')
  }
  return context
}