// Load environment variables first
import './env';
import { SQSClient } from '@aws-sdk/client-sqs';
import { SESClient } from '@aws-sdk/client-ses';

// Configure AWS clients
const awsConfig = {
  region: process.env.AWS_REGION || 'us-east-1',
  credentials: {
    accessKeyId: process.env.AWS_ACCESS_KEY_ID || '',
    secretAccessKey: process.env.AWS_SECRET_ACCESS_KEY || ''
  }
};

export const sqsClient = new SQSClient(awsConfig);
export const sesClient = new SESClient(awsConfig);

export const SQS_QUEUE_URL = process.env.AWS_SQS_QUEUE_URL;
export const SES_FROM_EMAIL = process.env.AWS_SES_FROM_EMAIL;