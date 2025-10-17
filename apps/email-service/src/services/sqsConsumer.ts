import { ReceiveMessageCommand, DeleteMessageCommand, Message } from '@aws-sdk/client-sqs';
import { sqsClient, SQS_QUEUE_URL } from '../config/aws';
import { EmailService } from './emailService';
import { EmailJob } from '@monorepo/shared';

export class SQSConsumer {
  private isRunning = false;

  async start() {
    console.log('check url', SQS_QUEUE_URL);
    if (!SQS_QUEUE_URL) {
      console.warn('⚠️ SQS_QUEUE_URL not configured - running in development mode without SQS');
      return;
    }

    this.isRunning = true;
    console.log('🔄 Starting SQS consumer...');

    this.poll();
  }

  stop() {
    this.isRunning = false;
    console.log('⏹️ Stopping SQS consumer...');
  }

  private async poll() {
    while (this.isRunning) {
      try {
        const command = new ReceiveMessageCommand({
          QueueUrl: SQS_QUEUE_URL!,
          MaxNumberOfMessages: 10,
          WaitTimeSeconds: 20, // Long polling
          VisibilityTimeout: 60
        });

        const result = await sqsClient.send(command);

        if (result.Messages && result.Messages.length > 0) {
          await Promise.all(
            result.Messages.map(message => this.processMessage(message))
          );
        }
      } catch (error) {
        console.error('❌ Error polling SQS:', error);
        // Wait before retrying
        await this.sleep(5000);
      }
    }
  }

  private async processMessage(message: Message) {
    try {
      if (!message.Body) {
        console.warn('⚠️ Received message without body');
        return;
      }

      const emailJob: EmailJob = JSON.parse(message.Body);
      console.log(`📧 Processing email job: ${emailJob.type} to ${emailJob.to}`);

      await this.sendEmail(emailJob);

      // Delete message from queue after successful processing
      if (message.ReceiptHandle) {
        const deleteCommand = new DeleteMessageCommand({
          QueueUrl: SQS_QUEUE_URL!,
          ReceiptHandle: message.ReceiptHandle
        });

        await sqsClient.send(deleteCommand);
        console.log(`✅ Email job completed and message deleted: ${emailJob.type}`);
      }
    } catch (error) {
      console.error('❌ Error processing message:', error);
      // Message will become visible again after visibility timeout
    }
  }

  private async sendEmail(emailJob: EmailJob) {
    switch (emailJob.type) {
      case 'verification':
        await EmailService.sendVerificationEmail(
          emailJob.to,
          emailJob.data.firstName,
          emailJob.data.verificationUrl
        );
        break;

      case 'password-reset':
        await EmailService.sendPasswordResetEmail(
          emailJob.to,
          emailJob.data.firstName,
          emailJob.data.resetUrl
        );
        break;

      case 'welcome':
        await EmailService.sendWelcomeEmail(
          emailJob.to,
          emailJob.data.firstName
        );
        break;

      default:
        throw new Error(`Unknown email job type: ${emailJob.type}`);
    }
  }

  private sleep(ms: number): Promise<void> {
    return new Promise(resolve => setTimeout(resolve, ms));
  }
}