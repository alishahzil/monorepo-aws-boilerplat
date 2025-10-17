import bcrypt from 'bcryptjs';
import jwt from 'jsonwebtoken';
import { v4 as uuidv4 } from 'uuid';
import { Database } from '../config/database';
import { RedisClient } from '../config/redis';
import { EmailService } from './emailService';
import { User, AuthTokens } from '@monorepo/shared';

export class AuthService {
  static async register(email: string, password: string, firstName: string, lastName: string) {
    const pool = Database.getPool();
    
    // Check if user already exists
    const existingUser = await pool.query('SELECT id FROM users WHERE email = $1', [email]);
    if (existingUser.rows.length > 0) {
      throw new Error('User already exists');
    }

    // Hash password
    const passwordHash = await bcrypt.hash(password, 12);

    // Create user
    const result = await pool.query(
      'INSERT INTO users (email, password_hash, first_name, last_name) VALUES ($1, $2, $3, $4) RETURNING *',
      [email, passwordHash, firstName, lastName]
    );

    const user = result.rows[0];

    // Generate verification token
    const verificationToken = uuidv4();
    const expiresAt = new Date(Date.now() + 24 * 60 * 60 * 1000); // 24 hours

    await pool.query(
      'INSERT INTO verification_tokens (user_id, token, type, expires_at) VALUES ($1, $2, $3, $4)',
      [user.id, verificationToken, 'email_verification', expiresAt]
    );

    // Send verification email
    await EmailService.sendVerificationEmail(email, verificationToken, firstName);

    return this.formatUser(user);
  }

  static async login(email: string, password: string): Promise<{ user: User; tokens: AuthTokens }> {
    const pool = Database.getPool();
    
    const result = await pool.query('SELECT * FROM users WHERE email = $1', [email]);
    if (result.rows.length === 0) {
      throw new Error('Invalid credentials');
    }

    const user = result.rows[0];
    const isValidPassword = await bcrypt.compare(password, user.password_hash);
    
    if (!isValidPassword) {
      throw new Error('Invalid credentials');
    }

    const tokens = await this.generateTokens(user.id);
    
    return {
      user: this.formatUser(user),
      tokens
    };
  }

  static async verifyEmail(token: string) {
    const pool = Database.getPool();
    
    const tokenResult = await pool.query(
      'SELECT * FROM verification_tokens WHERE token = $1 AND type = $2 AND expires_at > NOW()',
      [token, 'email_verification']
    );

    if (tokenResult.rows.length === 0) {
      throw new Error('Invalid or expired verification token');
    }

    const verificationToken = tokenResult.rows[0];

    // Update user as verified
    await pool.query('UPDATE users SET is_verified = TRUE WHERE id = $1', [verificationToken.user_id]);

    // Delete verification token
    await pool.query('DELETE FROM verification_tokens WHERE id = $1', [verificationToken.id]);

    return { message: 'Email verified successfully' };
  }

  static async forgotPassword(email: string) {
    const pool = Database.getPool();
    
    const userResult = await pool.query('SELECT * FROM users WHERE email = $1', [email]);
    if (userResult.rows.length === 0) {
      // Don't reveal if email exists
      return { message: 'If the email exists, a reset link has been sent' };
    }

    const user = userResult.rows[0];
    const resetToken = uuidv4();
    const expiresAt = new Date(Date.now() + 60 * 60 * 1000); // 1 hour

    // Delete existing reset tokens
    await pool.query('DELETE FROM verification_tokens WHERE user_id = $1 AND type = $2', [user.id, 'password_reset']);

    // Create new reset token
    await pool.query(
      'INSERT INTO verification_tokens (user_id, token, type, expires_at) VALUES ($1, $2, $3, $4)',
      [user.id, resetToken, 'password_reset', expiresAt]
    );

    // Send reset email
    await EmailService.sendPasswordResetEmail(email, resetToken, user.first_name);

    return { message: 'If the email exists, a reset link has been sent' };
  }

  static async resetPassword(token: string, newPassword: string) {
    const pool = Database.getPool();
    
    const tokenResult = await pool.query(
      'SELECT * FROM verification_tokens WHERE token = $1 AND type = $2 AND expires_at > NOW()',
      [token, 'password_reset']
    );

    if (tokenResult.rows.length === 0) {
      throw new Error('Invalid or expired reset token');
    }

    const resetToken = tokenResult.rows[0];
    const passwordHash = await bcrypt.hash(newPassword, 12);

    // Update password
    await pool.query('UPDATE users SET password_hash = $1 WHERE id = $2', [passwordHash, resetToken.user_id]);

    // Delete reset token
    await pool.query('DELETE FROM verification_tokens WHERE id = $1', [resetToken.id]);

    // Invalidate all refresh tokens for this user
    await pool.query('DELETE FROM refresh_tokens WHERE user_id = $1', [resetToken.user_id]);

    return { message: 'Password reset successfully' };
  }

  static async refreshToken(refreshToken: string): Promise<AuthTokens> {
    const pool = Database.getPool();
    
    const tokenResult = await pool.query(
      'SELECT * FROM refresh_tokens WHERE token = $1 AND expires_at > NOW()',
      [refreshToken]
    );

    if (tokenResult.rows.length === 0) {
      throw new Error('Invalid or expired refresh token');
    }

    const token = tokenResult.rows[0];
    
    // Delete old refresh token
    await pool.query('DELETE FROM refresh_tokens WHERE id = $1', [token.id]);

    // Generate new tokens
    return await this.generateTokens(token.user_id);
  }

  private static async generateTokens(userId: string): Promise<AuthTokens> {
    const pool = Database.getPool();
    
    const jwtSecret = process.env.JWT_SECRET;
    const jwtRefreshSecret = process.env.JWT_REFRESH_SECRET;
    
    if (!jwtSecret || !jwtRefreshSecret) {
      throw new Error('JWT secrets not configured');
    }
    
    const accessToken = jwt.sign(
      { userId },
      jwtSecret,
      { expiresIn: process.env.JWT_EXPIRES_IN || '15m' } as jwt.SignOptions
    );

    const refreshToken = jwt.sign(
      { userId },
      jwtRefreshSecret,
      { expiresIn: process.env.JWT_REFRESH_EXPIRES_IN || '7d' } as jwt.SignOptions
    );

    // Store refresh token in database
    const expiresAt = new Date(Date.now() + 7 * 24 * 60 * 60 * 1000); // 7 days
    await pool.query(
      'INSERT INTO refresh_tokens (user_id, token, expires_at) VALUES ($1, $2, $3)',
      [userId, refreshToken, expiresAt]
    );

    return { accessToken, refreshToken };
  }

  private static formatUser(user: any): User {
    return {
      id: user.id,
      email: user.email,
      firstName: user.first_name,
      lastName: user.last_name,
      isVerified: user.is_verified,
      createdAt: user.created_at,
      updatedAt: user.updated_at
    };
  }
}