import { Router, Request, Response, NextFunction } from 'express';
import { body, validationResult } from 'express-validator';
import { AuthService } from '../services/authService';
import { createApiResponse } from '@monorepo/shared';

const router = Router();

// Register
router.post('/register', [
  body('email').isEmail().normalizeEmail(),
  body('password').isLength({ min: 6 }),
  body('firstName').trim().isLength({ min: 1 }),
  body('lastName').trim().isLength({ min: 1 })
], async (req: Request, res: Response, next: NextFunction) => {
  try {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json(createApiResponse(false, undefined, 'Validation failed', errors.array()[0].msg));
    }

    const { email, password, firstName, lastName } = req.body;
    const user = await AuthService.register(email, password, firstName, lastName);
    
    res.status(201).json(createApiResponse(true, user, 'User registered successfully. Please check your email for verification.'));
  } catch (error: any) {
    if (error.message === 'User already exists') {
      return res.status(409).json(createApiResponse(false, undefined, undefined, error.message));
    }
    next(error);
  }
});

// Login
router.post('/login', [
  body('email').isEmail().normalizeEmail(),
  body('password').exists()
], async (req: Request, res: Response, next: NextFunction) => {
  try {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json(createApiResponse(false, undefined, 'Validation failed', errors.array()[0].msg));
    }

    const { email, password } = req.body;
    const result = await AuthService.login(email, password);
    
    res.json(createApiResponse(true, result, 'Login successful'));
  } catch (error: any) {
    if (error.message === 'Invalid credentials') {
      return res.status(401).json(createApiResponse(false, undefined, undefined, error.message));
    }
    next(error);
  }
});

// Verify email
router.post('/verify-email', [
  body('token').exists()
], async (req: Request, res: Response, next: NextFunction) => {
  try {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json(createApiResponse(false, undefined, 'Validation failed', errors.array()[0].msg));
    }

    const { token } = req.body;
    const result = await AuthService.verifyEmail(token);
    
    res.json(createApiResponse(true, result, 'Email verified successfully'));
  } catch (error: any) {
    if (error.message === 'Invalid or expired verification token') {
      return res.status(400).json(createApiResponse(false, undefined, undefined, error.message));
    }
    next(error);
  }
});

// Forgot password
router.post('/forgot-password', [
  body('email').isEmail().normalizeEmail()
], async (req: Request, res: Response, next: NextFunction) => {
  try {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json(createApiResponse(false, undefined, 'Validation failed', errors.array()[0].msg));
    }

    const { email } = req.body;
    const result = await AuthService.forgotPassword(email);
    
    res.json(createApiResponse(true, result));
  } catch (error) {
    next(error);
  }
});

// Reset password
router.post('/reset-password', [
  body('token').exists(),
  body('password').isLength({ min: 6 })
], async (req: Request, res: Response, next: NextFunction) => {
  try {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json(createApiResponse(false, undefined, 'Validation failed', errors.array()[0].msg));
    }

    const { token, password } = req.body;
    const result = await AuthService.resetPassword(token, password);
    
    res.json(createApiResponse(true, result, 'Password reset successfully'));
  } catch (error: any) {
    if (error.message === 'Invalid or expired reset token') {
      return res.status(400).json(createApiResponse(false, undefined, undefined, error.message));
    }
    next(error);
  }
});

// Refresh token
router.post('/refresh', [
  body('refreshToken').exists()
], async (req: Request, res: Response, next: NextFunction) => {
  try {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json(createApiResponse(false, undefined, 'Validation failed', errors.array()[0].msg));
    }

    const { refreshToken } = req.body;
    const tokens = await AuthService.refreshToken(refreshToken);
    
    res.json(createApiResponse(true, tokens, 'Tokens refreshed successfully'));
  } catch (error: any) {
    if (error.message === 'Invalid or expired refresh token') {
      return res.status(401).json(createApiResponse(false, undefined, undefined, error.message));
    }
    next(error);
  }
});

export { router as authRoutes };