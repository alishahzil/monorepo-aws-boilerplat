import dotenv from 'dotenv';
import express from 'express';
import { SQSConsumer } from './services/sqsConsumer';
import { RedisClient } from './config/redis';
import { NodemailerService } from './services/nodemailerService';

// Load environment variables
dotenv.config();

const app = express();
const PORT = process.env.PORT || 3002;

app.use(express.json());

// Health check
app.get('/health', (req, res) => {
  res.json({ status: 'OK', service: 'email-service', timestamp: new Date().toISOString() });
});

async function startServer() {
  try {
    // Initialize Redis
    await RedisClient.connect();
    console.log('✅ Redis connected');

    // Initialize email service based on environment
    if (process.env.EMAIL_PROVIDER === 'nodemailer' || process.env.NODE_ENV === 'development') {
      await NodemailerService.initialize();
      console.log('✅ Nodemailer initialized for development');
    }

    // Start SQS consumer
    const sqsConsumer = new SQSConsumer();
    await sqsConsumer.start();
    console.log('✅ SQS consumer started');

    app.listen(PORT, () => {
      console.log(`🚀 Email service running on port ${PORT}`);
    });
  } catch (error) {
    console.error('❌ Failed to start email service:', error);
    process.exit(1);
  }
}

startServer();