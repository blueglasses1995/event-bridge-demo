import { EventBridgeClient } from '@aws-sdk/client-eventbridge';
import { SQSClient } from '@aws-sdk/client-sqs';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient } from '@aws-sdk/lib-dynamodb';
import { S3Client } from '@aws-sdk/client-s3';
import { LambdaClient } from '@aws-sdk/client-lambda';
import dotenv from 'dotenv';

dotenv.config();

const isLocal = process.env.AWS_ENDPOINT_URL !== undefined;

const clientConfig = {
  region: process.env.AWS_REGION || 'us-east-1',
  ...(isLocal && {
    endpoint: process.env.AWS_ENDPOINT_URL,
    credentials: {
      accessKeyId: process.env.AWS_ACCESS_KEY_ID || 'test',
      secretAccessKey: process.env.AWS_SECRET_ACCESS_KEY || 'test',
    },
  }),
};

export const eventBridgeClient = new EventBridgeClient(clientConfig);
export const sqsClient = new SQSClient(clientConfig);

const dynamoDBClient = new DynamoDBClient(clientConfig);
export const dynamoDBDocClient = DynamoDBDocumentClient.from(dynamoDBClient);

export const s3Client = new S3Client(clientConfig);
export const lambdaClient = new LambdaClient(clientConfig);

export { dynamoDBClient };
