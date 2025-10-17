FROM node:18-alpine

WORKDIR /app

# Copy package files
COPY package*.json ./
COPY packages/shared/package*.json ./packages/shared/
COPY apps/email-service/package*.json ./apps/email-service/

# Install dependencies
RUN npm install

# Copy shared package
COPY packages/shared ./packages/shared
RUN cd packages/shared && npm run build

# Copy email service source
COPY apps/email-service ./apps/email-service

# Build email service
RUN cd apps/email-service && npm run build

EXPOSE 3002

CMD ["npm", "run", "start", "--prefix", "apps/email-service"]