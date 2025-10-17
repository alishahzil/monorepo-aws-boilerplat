import dotenv from 'dotenv';
import path from 'path';

// Load environment variables first, before any other imports
dotenv.config({ path: path.resolve(__dirname, '../../.env') });

// Debug environment variables
console.log('🔍 Environment loaded:');
console.log('AWS_SQS_QUEUE_URL:', process.env.AWS_SQS_QUEUE_URL);
console.log('NODE_ENV:', process.env.NODE_ENV);