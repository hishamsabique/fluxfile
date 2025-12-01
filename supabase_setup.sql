-- ============================================
-- Document Management System - Complete Database Setup
-- ============================================

-- Create clients table
CREATE TABLE IF NOT EXISTS clients (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  email text,
  phone text,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

-- Create documents table
CREATE TABLE IF NOT EXISTS documents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id uuid REFERENCES clients(id) ON DELETE CASCADE NOT NULL,
  document_name text NOT NULL,
  document_number text,
  file_url text,
  file_name text,
  expiry_date date NOT NULL,
  issue_date date,
  notes text DEFAULT '',
  status text DEFAULT 'valid',
  uploaded_by uuid REFERENCES auth.users(id) NOT NULL,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

-- Create staff profiles table
CREATE TABLE IF NOT EXISTS staff_profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  full_name text NOT NULL,
  role text DEFAULT 'staff' CHECK (role IN ('admin', 'staff')),
  is_active boolean DEFAULT true,
  created_at timestamptz DEFAULT now()
);

-- Enable Row Level Security
ALTER TABLE clients ENABLE ROW LEVEL SECURITY;
ALTER TABLE documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE staff_profiles ENABLE ROW LEVEL SECURITY;

-- Create storage bucket for documents
INSERT INTO storage.buckets (id, name, public)
VALUES ('documents', 'documents', false)
ON CONFLICT (id) DO NOTHING;

-- Create function to check if user is active staff
CREATE OR REPLACE FUNCTION is_active_staff()
RETURNS boolean AS $$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM staff_profiles
    WHERE id = auth.uid()
    AND is_active = true
  );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ============================================
-- RLS Policies for staff_profiles
-- ============================================

CREATE POLICY "Users can view their own profile"
  ON staff_profiles FOR SELECT
  TO authenticated
  USING (auth.uid() = id);

CREATE POLICY "Users can insert their own profile"
  ON staff_profiles FOR INSERT
  TO authenticated
  WITH CHECK (auth.uid() = id);

CREATE POLICY "Users can update their own profile"
  ON staff_profiles FOR UPDATE
  TO authenticated
  USING (auth.uid() = id)
  WITH CHECK (auth.uid() = id);

-- ============================================
-- RLS Policies for clients
-- ============================================

CREATE POLICY "Active staff can view clients"
  ON clients FOR SELECT
  TO authenticated
  USING (is_active_staff());

CREATE POLICY "Active staff can insert clients"
  ON clients FOR INSERT
  TO authenticated
  WITH CHECK (is_active_staff());

CREATE POLICY "Active staff can update clients"
  ON clients FOR UPDATE
  TO authenticated
  USING (is_active_staff())
  WITH CHECK (is_active_staff());

CREATE POLICY "Active staff can delete clients"
  ON clients FOR DELETE
  TO authenticated
  USING (is_active_staff());

-- ============================================
-- RLS Policies for documents
-- ============================================

CREATE POLICY "Active staff can view documents"
  ON documents FOR SELECT
  TO authenticated
  USING (is_active_staff());

CREATE POLICY "Active staff can insert documents"
  ON documents FOR INSERT
  TO authenticated
  WITH CHECK (is_active_staff());

CREATE POLICY "Active staff can update documents"
  ON documents FOR UPDATE
  TO authenticated
  USING (is_active_staff())
  WITH CHECK (is_active_staff());

CREATE POLICY "Active staff can delete documents"
  ON documents FOR DELETE
  TO authenticated
  USING (is_active_staff());

-- ============================================
-- Storage policies for documents bucket
-- ============================================

CREATE POLICY "Authenticated staff can upload documents"
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'documents' AND
    EXISTS (
      SELECT 1 FROM staff_profiles
      WHERE staff_profiles.id = auth.uid()
      AND staff_profiles.is_active = true
    )
  );

CREATE POLICY "Authenticated staff can view documents"
  ON storage.objects FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'documents' AND
    EXISTS (
      SELECT 1 FROM staff_profiles
      WHERE staff_profiles.id = auth.uid()
      AND staff_profiles.is_active = true
    )
  );

CREATE POLICY "Authenticated staff can delete documents"
  ON storage.objects FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'documents' AND
    EXISTS (
      SELECT 1 FROM staff_profiles
      WHERE staff_profiles.id = auth.uid()
      AND staff_profiles.is_active = true
    )
  );

-- ============================================
-- Indexes for better performance
-- ============================================

CREATE INDEX IF NOT EXISTS idx_documents_client_id ON documents(client_id);
CREATE INDEX IF NOT EXISTS idx_documents_expiry_date ON documents(expiry_date);
CREATE INDEX IF NOT EXISTS idx_documents_status ON documents(status);
CREATE INDEX IF NOT EXISTS idx_documents_uploaded_by ON documents(uploaded_by);

-- ============================================
-- Functions and Triggers
-- ============================================

-- Function to automatically update status based on expiry date
CREATE OR REPLACE FUNCTION update_document_status()
RETURNS trigger AS $$
BEGIN
  IF NEW.expiry_date < CURRENT_DATE THEN
    NEW.status = 'expired';
  ELSIF NEW.expiry_date <= CURRENT_DATE + INTERVAL '30 days' THEN
    NEW.status = 'expiring_soon';
  ELSE
    NEW.status = 'valid';
  END IF;

  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Trigger to update status on insert/update
DROP TRIGGER IF EXISTS trigger_update_document_status ON documents;
CREATE TRIGGER trigger_update_document_status
  BEFORE INSERT OR UPDATE OF expiry_date ON documents
  FOR EACH ROW
  EXECUTE FUNCTION update_document_status();

-- Function to update updated_at timestamp
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS trigger AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Triggers for updated_at
DROP TRIGGER IF EXISTS update_clients_updated_at ON clients;
CREATE TRIGGER update_clients_updated_at
  BEFORE UPDATE ON clients
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS update_documents_updated_at ON documents;
CREATE TRIGGER update_documents_updated_at
  BEFORE UPDATE ON documents
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at_column();

-- ============================================
-- Create Admin User (Optional)
-- ============================================

-- To create an admin user, run this separately with your desired credentials:
/*
INSERT INTO auth.users (
  instance_id,
  id,
  aud,
  role,
  email,
  encrypted_password,
  email_confirmed_at,
  raw_app_meta_data,
  raw_user_meta_data,
  created_at,
  updated_at,
  confirmation_token,
  email_change,
  email_change_token_new,
  recovery_token
) VALUES (
  '00000000-0000-0000-0000-000000000000',
  gen_random_uuid(),
  'authenticated',
  'authenticated',
  'admin@company.com',
  crypt('admin123456', gen_salt('bf')),
  NOW(),
  '{"provider":"email","providers":["email"]}',
  '{}',
  NOW(),
  NOW(),
  '',
  '',
  '',
  ''
)
RETURNING id;

-- Then create the staff profile (replace the UUID with the one returned above):
INSERT INTO staff_profiles (id, full_name, role, is_active)
VALUES ('YOUR-USER-ID-HERE', 'Admin User', 'admin', true);
*/
