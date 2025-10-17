FROM node:18-alpine

WORKDIR /app

# Copy package files
COPY package*.json ./
COPY packages/shared/package*.json ./packages/shared/
COPY apps/backend/package*.json ./apps/backend/

# Install dependencies
RUN npm install

# Copy shared package
COPY packages/shared ./packages/shared
RUN cd packages/shared && npm run build

# Copy backend source
COPY apps/backend ./apps/backend

# Build backend
RUN cd apps/backend && npm run build

EXPOSE 3001

CMD ["npm", "run", "start", "--prefix", "apps/backend"]