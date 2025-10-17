import pug from 'pug';
import path from 'path';
import { SendEmailCommand } from '@aws-sdk/client-ses';
import { sesClient, SES_FROM_EMAIL } from '../config/aws';
import { NodemailerService } from './nodemailerService';

export class EmailService {
  private static templatesPath = path.join(__dirname, '../templates');

  static async sendVerificationEmail(to: string, firstName: string, verificationUrl: string) {
    // Use nodemailer in development, SES in production
    if (process.env.EMAIL_PROVIDER === 'nodemailer' || process.env.NODE_ENV === 'development') {
      return await NodemailerService.sendVerificationEmail(to, firstName, verificationUrl);
    }

    const html = pug.renderFile(path.join(this.templatesPath, 'verification.pug'), {
      firstName,
      verificationUrl,
      frontendUrl: process.env.FRONTEND_URL
    });

    const text = `Hi ${firstName},\n\nPlease verify your email by clicking the link below:\n${verificationUrl}\n\nIf you didn't create an account, please ignore this email.`;

    await this.sendEmail(to, 'Verify Your Email Address', html, text);
  }

  static async sendPasswordResetEmail(to: string, firstName: string, resetUrl: string) {
    // Use nodemailer in development, SES in production
    if (process.env.EMAIL_PROVIDER === 'nodemailer' || process.env.NODE_ENV === 'development') {
      return await NodemailerService.sendPasswordResetEmail(to, firstName, resetUrl);
    }

    const html = pug.renderFile(path.join(this.templatesPath, 'password-reset.pug'), {
      firstName,
      resetUrl,
      frontendUrl: process.env.FRONTEND_URL
    });

    const text = `Hi ${firstName},\n\nYou requested a password reset. Click the link below to reset your password:\n${resetUrl}\n\nIf you didn't request this, please ignore this email.`;

    await this.sendEmail(to, 'Reset Your Password', html, text);
  }

  static async sendWelcomeEmail(to: string, firstName: string) {
    // Use nodemailer in development, SES in production
    if (process.env.EMAIL_PROVIDER === 'nodemailer' || process.env.NODE_ENV === 'development') {
      return await NodemailerService.sendWelcomeEmail(to, firstName);
    }

    const html = pug.renderFile(path.join(this.templatesPath, 'welcome.pug'), {
      firstName,
      frontendUrl: process.env.FRONTEND_URL
    });

    const text = `Hi ${firstName},\n\nWelcome to our platform! We're excited to have you on board.\n\nGet started by exploring our features.`;

    await this.sendEmail(to, 'Welcome to Our Platform!', html, text);
  }

  private static async sendEmail(to: string, subject: string, html: string, text: string) {
    if (!SES_FROM_EMAIL) {
      console.warn('⚠️ SES_FROM_EMAIL not configured - simulating email in development mode');
      console.log(`📧 [DEV MODE] Would send email:`);
      console.log(`📧 [DEV MODE] To: ${to}`);
      console.log(`📧 [DEV MODE] Subject: ${subject}`);
      console.log(`📧 [DEV MODE] Text: ${text}`);
      return { MessageId: 'dev-mode-' + Date.now() };
    }

    const command = new SendEmailCommand({
      Source: SES_FROM_EMAIL,
      Destination: {
        ToAddresses: [to]
      },
      Message: {
        Subject: {
          Data: subject,
          Charset: 'UTF-8'
        },
        Body: {
          Html: {
            Data: html,
            Charset: 'UTF-8'
          },
          Text: {
            Data: text,
            Charset: 'UTF-8'
          }
        }
      }
    });

    try {
      const result = await sesClient.send(command);
      console.log(`✅ Email sent to ${to}: ${result.MessageId}`);
      return result;
    } catch (error) {
      console.error(`❌ Failed to send email to ${to}:`, error);
      throw error;
    }
  }
}