# Step 0: AWS safe setup

Do this once before writing any code. Goal: you can't get a surprise bill, and you never use the root account for daily work.

Time: about 45 minutes.

---

## Part A: Lock down the root account (last time you use root)

The **root user** is the email address you signed up with. It can do anything, including close the account, so we lock it away.

1. Go to https://console.aws.amazon.com and sign in as **Root user** (your email).
2. Top right, click your account name, then **Security credentials**.
3. Under **Multi-factor authentication (MFA)**, click **Assign MFA device**.
   - Name: `root-mfa`
   - Type: **Authenticator app** (Google Authenticator, Microsoft Authenticator or Authy on your phone)
   - Scan the QR code and enter two codes in a row.
4. On the same page, under **Access keys**: there should be **none**. If any exist, delete them. Root must never have access keys.

## Part B: Let IAM users see billing (root only)

By default, only root can see billing. Turn on access so your IAM user can manage budgets.

1. Still as root, click your account name, then **Account**.
2. Scroll to **IAM user and role access to Billing information**, click **Edit**.
3. Tick **Activate IAM Access**, then **Update**.

## Part C: Billing alerts

1. Search bar: type **Budgets** and open **AWS Budgets**.
2. Click **Create budget**, choose **Use a template (simplified)**.
3. Create **two** budgets:

| Template | Name | Amount | Why |
|---|---|---|---|
| **Zero spend budget** | `zero-spend` | $0.01 | Emails you the moment *anything* costs money |
| **Monthly cost budget** | `monthly-5usd` | $5 | Emails you at 85% and 100% of $5, plus a forecast warning |

4. Put your email in the **Email recipients** box for both. Click **Create budget**.
5. Search bar: **Billing and Cost Management**, then **Billing preferences** (left menu).
   - Under **Alert preferences**, click **Edit**, tick **Receive AWS Free Tier alerts**, enter your email, **Update**.

> Budgets only *warn* you, they don't stop spending. That's why we also keep costs low by design (see Part G).

## Part D: Create your admin IAM user

You'll use this user for everything from now on.

1. Search bar: **IAM**.
2. Left menu: **User groups**, then **Create group**.
   - Group name: `admins`
   - Attach policy: tick **AdministratorAccess**
   - **Create user group**

   > ⚠️ Pick the policy named exactly `AdministratorAccess`. The search also shows `AdministratorAccess-Amplify`, which only covers AWS Amplify; with it, the user gets "Access denied" almost everywhere.
3. Left menu: **Users**, then **Create user**.
   - User name: `avais-admin` (any name you like)
   - Tick **Provide user access to the AWS Management Console**
   - Choose **I want to create an IAM user**
   - Custom password, untick "must create a new password" if you like
   - **Next**, choose **Add user to group**, tick `admins`, **Next**, **Create user**.
4. On the success page, **copy the Console sign-in URL** (looks like `https://123456789012.signin.aws.amazon.com/console`). Save it in your password manager or a browser bookmark. Don't open it yet: Chrome holds one AWS login at a time, so it would sign root out.
5. Before signing out, open **Users**, `avais-admin`, **Permissions** tab and check it shows `AdministratorAccess` attached via group `admins`.
6. **Sign out of root.**

> Why AdministratorAccess? This is *your* human user for building things. "Least privilege" in this project applies to what the **pipeline** gets: the Lambda and Glue job will each get their own tiny role in Terraform. That's the part recruiters look for.

## Part E: Secure the IAM user

1. Open the sign-in URL from step D4 and log in as `avais-admin`. (Do Part C, budgets, as this user rather than root.)
2. Top right, your name, **Security credentials**, **Assign MFA device**, same as Part A (name it `avais-admin-mfa`).
3. Sign out and back in to check MFA works.
4. Top right, pick your **Region** and stick with it for the whole project. This project uses **Europe (Frankfurt) `eu-central-1`**: close to you, and where Project 1 already lives.

## Part F: Install the tools

Open **PowerShell** (Start menu, type PowerShell) and run each command one at a time.

Install the AWS CLI:

```powershell
winget install -e --id Amazon.AWSCLI
```

Install Terraform:

```powershell
winget install -e --id Hashicorp.Terraform
```

**Close PowerShell and open it again** so it finds the new programs. For everything after installing, use a **normal** (non-administrator) window: Windows **Terminal** works well. Its prompt starts at `PS C:\Users\<you>>`, not `C:\WINDOWS\system32`. Then check:

```powershell
aws --version
```

```powershell
terraform -version
```

Both should print a version number.

### Connect the CLI to your account

**Option 1 (recommended, no long-lived keys):** sign in with the browser.

```powershell
aws configure set region eu-central-1
```

```powershell
aws login
```

A browser opens; sign in as `avais-admin` with MFA. The login lasts for a session and you just run `aws login` again when it expires.

**Option 2 (only if `aws login` isn't recognised):** access keys.

1. Console, IAM, Users, `avais-admin`, **Security credentials** tab, **Create access key**, choose **Command Line Interface (CLI)**, tick the confirmation, **Create**.
2. Run this and paste the values when asked (region `eu-central-1`, output `json`):

```powershell
aws configure
```

3. **Never** paste these keys into code, a file in this folder, a screenshot, or a chat. They are saved outside the project in `C:\Users\<you>\.aws\`.

### Check it worked

```powershell
aws sts get-caller-identity
```

You should see your 12-digit account number and an `Arn` ending in `user/avais-admin`. If it says `root`, stop and redo Part F.

## Part G: Cost notes for this project

| Service | Cost for us | How we keep it low |
|---|---|---|
| Lambda, EventBridge, S3, Data Catalog, CloudWatch | Pennies or free tier | Small data, hourly runs |
| **Glue job** | ~$0.44 per DPU-hour, **not free tier** | Run it **daily**, not hourly; 2 workers; short timeout |
| Athena | $5 per TB scanned | Parquet + date partitions mean we scan KBs |

Rule of thumb: if you stop working on the project for a while, run `terraform destroy` (we'll set this up later).

---

## Done checklist

- [ ] Root has MFA and no access keys
- [ ] IAM billing access activated
- [ ] `zero-spend` and `monthly-5usd` budgets created
- [ ] Free Tier email alerts on
- [ ] `avais-admin` user in `admins` group, with MFA
- [ ] Region chosen: `eu-central-1`
- [ ] `aws --version` and `terraform -version` work
- [ ] `aws sts get-caller-identity` shows `avais-admin`
