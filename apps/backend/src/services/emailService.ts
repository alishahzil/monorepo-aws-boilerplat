import { SendMessageCommand } from '@aws-sdk/client-sqs';
import { sqsClient, SQS_QUEUE_URL } from '../config/aws';
import { EmailJob } from '@monorepo/shared';

export class EmailService {
  static async sendVerificationEmail(email: string, token: string, firstName: string) {
    const emailJob: EmailJob = {
      type: 'verification',
      to: email,
      data: {
        firstName,
        verificationUrl: `${process.env.FRONTEND_URL}/verify-email?token=${token}`
      }
    };

    await this.queueEmail(emailJob);
  }

  static async sendPasswordResetEmail(email: string, token: string, firstName: string) {
    const emailJob: EmailJob = {
      type: 'password-reset',
      to: email,
      data: {
        firstName,
        resetUrl: `${process.env.FRONTEND_URL}/reset-password?token=${token}`
      }
    };

    await this.queueEmail(emailJob);
  }

  static async sendWelcomeEmail(email: string, firstName: string) {
    const emailJob: EmailJob = {
      type: 'welcome',
      to: email,
      data: {
        firstName
      }
    };

    await this.queueEmail(emailJob);
  }

  private static async queueEmail(emailJob: EmailJob) {
    console.log('check again sqs', SQS_QUEUE_URL)
    if (!SQS_QUEUE_URL) {
      console.warn('⚠️ SQS_QUEUE_URL not configured - simulating email in development mode');
      console.log(`📧 [DEV MODE] Would send ${emailJob.type} email to ${emailJob.to}`);
      console.log(`📧 [DEV MODE] Email data:`, emailJob.data);
      return;
    }

    try {
      const command = new SendMessageCommand({
        QueueUrl: SQS_QUEUE_URL,
        MessageBody: JSON.stringify(emailJob),
        MessageAttributes: {
          type: {
            DataType: 'String',
            StringValue: emailJob.type
          }
        }
      });

      await sqsClient.send(command);
      console.log(`📧 Email job queued: ${emailJob.type} to ${emailJob.to}`);
    } catch (error) {
      console.error('❌ Failed to queue email:', error);
      throw error;
    }
  }
}