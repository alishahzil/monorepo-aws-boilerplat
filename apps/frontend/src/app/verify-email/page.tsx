'use client'

import { useEffect, useState } from 'react'
import { useRouter, useSearchParams } from 'next/navigation'
import { authApi } from '@/lib/api'
import toast from 'react-hot-toast'

export default function VerifyEmail() {
  const [loading, setLoading] = useState(true)
  const [success, setSuccess] = useState(false)
  const router = useRouter()
  const searchParams = useSearchParams()
  const token = searchParams.get('token')

  useEffect(() => {
    if (!token) {
      toast.error('Invalid verification link')
      router.push('/login')
      return
    }

    verifyEmail()
  }, [token])

  const verifyEmail = async () => {
    try {
      await authApi.verifyEmail(token!)
      setSuccess(true)
      toast.success('Email verified successfully!')
      setTimeout(() => {
        router.push('/login')
      }, 3000)
    } catch (error: any) {
      const message = error.response?.data?.error || 'Verification failed'
      toast.error(message)
      setTimeout(() => {
        router.push('/login')
      }, 3000)
    } finally {
      setLoading(false)
    }
  }

  return (
    <div className="min-h-screen flex items-center justify-center bg-gray-50 py-12 px-4 sm:px-6 lg:px-8">
      <div className="max-w-md w-full space-y-8">
        <div className="text-center">
          {loading ? (
            <div>
              <div className="animate-spin rounded-full h-12 w-12 border-b-2 border-indigo-600 mx-auto"></div>
              <h2 className="mt-6 text-2xl font-bold text-gray-900">
                Verifying your email...
              </h2>
            </div>
          ) : success ? (
            <div>
              <div className="mx-auto flex items-center justify-center h-12 w-12 rounded-full bg-green-100">
                <svg className="h-6 w-6 text-green-600" fill="none" viewBox="0 0 24 24" stroke="currentColor">
                  <path strokeLinecap="round" strokeLinejoin="round" strokeWidth={2} d="M5 13l4 4L19 7" />
                </svg>
              </div>
              <h2 className="mt-6 text-2xl font-bold text-gray-900">
                Email Verified!
              </h2>
              <p className="mt-2 text-gray-600">
                Your email has been successfully verified. Redirecting to login...
              </p>
            </div>
          ) : (
            <div>
              <div className="mx-auto flex items-center justify-center h-12 w-12 rounded-full bg-red-100">
                <svg className="h-6 w-6 text-red-600" fill="none" viewBox="0 0 24 24" stroke="currentColor">
                  <path strokeLinecap="round" strokeLinejoin="round" strokeWidth={2} d="M6 18L18 6M6 6l12 12" />
                </svg>
              </div>
              <h2 className="mt-6 text-2xl font-bold text-gray-900">
                Verification Failed
              </h2>
              <p className="mt-2 text-gray-600">
                The verification link is invalid or has expired. Redirecting to login...
              </p>
            </div>
          )}
        </div>
      </div>
    </div>
  )
}