# CuvAide API

# Development

## Running locally

1. Create an `.env.dev` file (copy from `.env.example`)
2. Populate all the env vars (take values from 1password shared vault, "Dev keys")
3. Run `bundle install`
4. Run `docker compose up -d`
5. Run `bin/rails db:prepare`
6. Run `bin/rails s`

Be sure to check out the [dev guide](./docs/dev-guide.md) for more information on how to develop for this project.

# Deploying to production

## Deploying from GitHub Action (recommended)

1. Head to the Actions tab in this repo and click on the `Deploy to Prod` workflow.
2. Click on the `Run workflow` button.

## Deploying to prod from a local dev machine

1. Create an `.env.prod` file (copy from `.env.example`)
2. Populate all the env vars (take values from 1password shared vault, "Prod keys")
3. Open a new shell on the this project's source folder
4. On this new shell, run:

   ```
   set -a
   source .env.prod
   set +a
   ```

5. Run `kamal deploy` (or `kamal setup` if it's the first time to a new machine)


 # Deploy to Azure


You need to build the docker container using the command:

```
docker build . --platform linux/amd64 -t cuvaideapistaging.azurecr.io/cuvaideapistaging
```

After that use the az acr command to push:

```
az acr login --name -t cuvaideapistaging
docker push cuvaideapistaging.azurecr.io/cuvaideapistaging
```

On Azure, ACR is used to save the image and container App is used to run the docker

```
az containerapp update \
  --name cuvaide-api-staging \
  --resource-group trajan \
  --image cuvaideapistaging.azurecr.io/cuvaideapistaging:latest
```