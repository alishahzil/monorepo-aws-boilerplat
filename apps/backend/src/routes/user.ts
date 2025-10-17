import { Router, NextFunction } from 'express';
import { authenticateToken, AuthRequest } from '../middleware/auth';
import { Database } from '../config/database';
import { createApiResponse } from '@monorepo/shared';

const router = Router();

// Get current user profile
router.get('/profile', authenticateToken, async (req: AuthRequest, res, next) => {
  try {
    const pool = Database.getPool();
    const result = await pool.query(
      'SELECT id, email, first_name, last_name, is_verified, created_at, updated_at FROM users WHERE id = $1',
      [req.user!.id]
    );

    if (result.rows.length === 0) {
      return res.status(404).json(createApiResponse(false, undefined, undefined, 'User not found'));
    }

    const user = result.rows[0];
    const formattedUser = {
      id: user.id,
      email: user.email,
      firstName: user.first_name,
      lastName: user.last_name,
      isVerified: user.is_verified,
      createdAt: user.created_at,
      updatedAt: user.updated_at
    };

    res.json(createApiResponse(true, formattedUser));
  } catch (error) {
    next(error);
  }
});

export { router as userRoutes };