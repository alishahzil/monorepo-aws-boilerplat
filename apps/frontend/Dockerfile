FROM node:18-alpine

WORKDIR /app

# Copy package files
COPY package*.json ./
COPY packages/shared/package*.json ./packages/shared/
COPY apps/frontend/package*.json ./apps/frontend/

# Install dependencies
RUN npm install

# Copy shared package
COPY packages/shared ./packages/shared
RUN cd packages/shared && npm run build

# Copy frontend source
COPY apps/frontend ./apps/frontend

# Build frontend
RUN cd apps/frontend && npm run build

EXPOSE 3000

CMD ["npm", "run", "start", "--prefix", "apps/frontend"]