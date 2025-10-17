import nodemailer from 'nodemailer';
import { renderFile } from 'pug';
import path from 'path';

export class NodemailerService {
  private static transporter: nodemailer.Transporter;

  static async initialize() {
    // Create test account if no SMTP credentials provided
    if (!process.env.SMTP_USER || !process.env.SMTP_PASS) {
      console.log('📧 Creating test email account...');
      const testAccount = await nodemailer.createTestAccount();
      
      this.transporter = nodemailer.createTransport({
        host: 'smtp.ethereal.email',
        port: 587,
        secure: false,
        auth: {
          user: testAccount.user,
          pass: testAccount.pass,
        },
      });

      console.log('✅ Test email account created:');
      console.log(`   User: ${testAccount.user}`);
      console.log(`   Pass: ${testAccount.pass}`);
      console.log('   Preview emails at: https://ethereal.email');
    } else {
      // Use provided SMTP credentials
      this.transporter = nodemailer.createTransport({
        host: process.env.SMTP_HOST,
        port: parseInt(process.env.SMTP_PORT || '587'),
        secure: process.env.SMTP_SECURE === 'true',
        auth: {
          user: process.env.SMTP_USER,
          pass: process.env.SMTP_PASS,
        },
      });
    }

    // Verify connection
    try {
      await this.transporter.verify();
      console.log('✅ Nodemailer SMTP connection verified');
    } catch (error) {
      console.error('❌ Nodemailer SMTP connection failed:', error);
    }
  }

  static async sendVerificationEmail(to: string, firstName: string, verificationUrl: string) {
    const templatePath = path.join(__dirname, '../templates/verification.pug');
    const html = renderFile(templatePath, {
      firstName,
      verificationUrl,
      frontendUrl: process.env.FRONTEND_URL
    });

    const mailOptions = {
      from: process.env.FROM_EMAIL || 'noreply@localhost.dev',
      to,
      subject: 'Verify Your Email Address',
      html
    };

    const info = await this.transporter.sendMail(mailOptions);
    console.log('📧 Verification email sent:', info.messageId);
    
    // Log preview URL for Ethereal Email
    if (info.previewURL) {
      console.log('🔗 Preview URL:', nodemailer.getTestMessageUrl(info));
    }

    return info;
  }

  static async sendPasswordResetEmail(to: string, firstName: string, resetUrl: string) {
    const templatePath = path.join(__dirname, '../templates/password-reset.pug');
    const html = renderFile(templatePath, {
      firstName,
      resetUrl,
      frontendUrl: process.env.FRONTEND_URL
    });

    const mailOptions = {
      from: process.env.FROM_EMAIL || 'noreply@localhost.dev',
      to,
      subject: 'Reset Your Password',
      html
    };

    const info = await this.transporter.sendMail(mailOptions);
    console.log('📧 Password reset email sent:', info.messageId);
    
    if (info.previewURL) {
      console.log('🔗 Preview URL:', nodemailer.getTestMessageUrl(info));
    }

    return info;
  }

  static async sendWelcomeEmail(to: string, firstName: string) {
    const templatePath = path.join(__dirname, '../templates/welcome.pug');
    const html = renderFile(templatePath, {
      firstName,
      frontendUrl: process.env.FRONTEND_URL
    });

    const mailOptions = {
      from: process.env.FROM_EMAIL || 'noreply@localhost.dev',
      to,
      subject: 'Welcome to Our Platform!',
      html
    };

    const info = await this.transporter.sendMail(mailOptions);
    console.log('📧 Welcome email sent:', info.messageId);
    
    if (info.previewURL) {
      console.log('🔗 Preview URL:', nodemailer.getTestMessageUrl(info));
    }

    return info;
  }
}