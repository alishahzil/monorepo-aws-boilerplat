// Define a partial state type for persistence
export interface PersistedState {
  auth?: {
    user: any
    token: string | null
  }
  ui?: {
    theme: 'light' | 'dark'
    sidebarOpen: boolean
  }
}

export const loadState = (): PersistedState | undefined => {
  try {
    if (typeof window === 'undefined') return undefined
    
    const serializedState = localStorage.getItem('reduxState')
    if (serializedState === null) {
      return undefined
    }
    return JSON.parse(serializedState)
  } catch (err) {
    console.warn('Failed to load state from localStorage:', err)
    return undefined
  }
}

export const saveState = (state: any) => {
  try {
    if (typeof window === 'undefined') return
    
    // Only persist certain parts of the state
    const stateToPersist = {
      auth: {
        user: state.auth.user,
        token: state.auth.token,
      },
      ui: {
        theme: state.ui.theme,
        sidebarOpen: state.ui.sidebarOpen,
      },
    }
    
    const serializedState = JSON.stringify(stateToPersist)
    localStorage.setItem('reduxState', serializedState)
  } catch (err) {
    console.warn('Failed to save state to localStorage:', err)
  }
}